"""AI uç noktaları: OCR, yinelenen ödeme tespiti ve gider tahmini."""
from typing import List, Optional

from fastapi import APIRouter, File, HTTPException, UploadFile
from pydantic import BaseModel

from . import forecast as fc
from . import belge, ocr, recurring
from .fx import current_rates
from .textutil import gorunen_ad

router = APIRouter(prefix="/ai", tags=["AI"])

class Tx(BaseModel):
    date: str
    merchant: str
    amount: float
    currency: str = "TRY"

class TxList(BaseModel):
    transactions: List[Tx]
    months_ahead: int = 3

@router.get("/saglik")
def saglik():
    return {"durum": "Çalışıyor", "modeller": list(fc.available_models()),
            "tespit_modeli": recurring.load_model() is not None}

async def _read(f: UploadFile) -> bytes:
    data = await f.read()
    if len(data) > 15 * 1024 * 1024:
        raise HTTPException(413, "Dosya 15 MB'tan büyük olamaz.")
    return data

@router.get("/kurlar")
def kurlar():
    """Güncel döviz kurları (1 birim = ? TL). Kaynak: TCMB gösterge kurları
    (döviz satış); uygulamadaki tüm çevirmeler bu değerleri kullanır."""
    return current_rates()

@router.post("/ocr")
async def ocr_tek(file: UploadFile = File(...)):
    """Tek görsel: işlem satırları + tekli fiş özeti."""
    try:
        r = ocr.extract(await _read(file))
    except ValueError as e:
        raise HTTPException(400, str(e))
    r["receipt"] = ocr.parse_receipt(r["text"], r["transactions"])
    return r

def _forecast_for(txs, merchants, h):
    rates = current_rates()
    months, y = fc.monthly_totals(txs, rates, only_recurring_merchants=merchants)
    out = fc.forecast(months, y, h) if y else {"history": [], "forecast": [], "model": None, "backtest": {}}
    out["kurlar"] = rates
    return out

@router.get("/surum")
def surum():
    """Hangi backend sürümünün çalıştığını gösterir (eski süreç açık mı kontrolü)."""
    return {"surum": "14 Aralik - doviz ve dosya bazli sonuc", "ekstre_ozet_filtresi": True,
            "doviz_cevirme": True, "dosya_bazli_sonuc": True}

_ASAMA_MESAJ = {
    "islem_satiri": "Dosyadaki metin okundu ama tarih ve tutar içeren işlem satırı tanınmadı "
                    "(satır biçimi desteklenmiyor olabilir).",
    "ocr": "Dosyada okunabilir metin yok; görüntü tanıma (OCR) ile de işlem satırı bulunamadı. "
           "Daha net bir görsel ya da bankanın indirilebilir PDF/CSV ekstresini deneyin.",
    "csv": "CSV dosyasında tarih ve tutar sütunu bulunamadı.",
}

@router.post("/ekstre-analiz")
async def ekstre_analiz(files: List[UploadFile] = File(...), months_ahead: int = 3):
    """Birden çok ekstre dosyası (görsel / PDF / CSV): okuma -> tespit -> tahmin.
    Her dosya ayrı ayrı okunur; sonuç 'gorseller' listesinde dosya bazında döner
    (durum: okundu / islem_yok / okunamadi, okunamadıysa hangi aşamada kaldığı)."""
    all_tx, per_image, gorulen = [], [], {}
    for f in files:
        ad = f.filename or "ekstre"
        try:
            r = belge.oku(await _read(f), ad)
        except HTTPException as e:
            per_image.append({"dosya": ad, "durum": "okunamadi", "asama": "dosya", "hata": e.detail}); continue
        except ValueError as e:
            per_image.append({"dosya": ad, "durum": "okunamadi", "asama": "dosya", "hata": str(e)}); continue
        except Exception as e:  # beklenmeyen hata: sessizce boş sonuç dönmesin
            per_image.append({"dosya": ad, "durum": "okunamadi", "asama": "okuma",
                              "hata": f"Dosya okunurken hata oluştu: {type(e).__name__}"}); continue
        kayit = {"dosya": ad, "tur": r["tur"], "yontem": r["yontem"], "kart": r.get("kart"),
                 "donem": r.get("donem"), "kaynak_id": r.get("kaynak_id"),
                 "islem_sayisi": len(r["transactions"]),
                 "doviz_islem_sayisi": sum(1 for t in r["transactions"] if t.get("currency") not in ("TRY", None))}
        if r.get("uyari"):
            kayit["uyari"] = r["uyari"]
        if r.get("kaynak_id") in gorulen:
            kayit.update(durum="ayni_dosya", hata=f"Bu dosya aynı yüklemede iki kez seçilmiş ({gorulen[r['kaynak_id']]}); "
                                                  "işlemleri bir kez sayıldı.")
        elif not r["transactions"]:
            asama = r.get("asama") or ("csv" if r["tur"] == "csv" else "ocr")
            kayit.update(durum="islem_yok", asama=asama, hata=_ASAMA_MESAJ.get(asama, "İşlem bulunamadı."))
        else:
            kayit["durum"] = "okundu"
        gorulen.setdefault(r.get("kaynak_id"), ad)
        per_image.append(kayit)
        all_tx += r["transactions"]
    out = _analyze(all_tx, months_ahead)
    out["gorseller"] = per_image
    return out

def _dedupe(txs):
    """Aynı işlemi bir kez say.
    1) Aynı dosya yeniden yüklendiyse (aynı kaynak_id + satır sırası) ikinci kopya atılır.
    2) Farklı ekstrelerde aynı işlem (tarih, işyeri, tutar, para birimi, kart) varsa: her ekstrede
       kaç kez geçtiğine bakılır, en çok geçtiği sayı kadar tutulur. Böylece aynı ekstrede gerçekten
       iki kez yapılmış eş işlem (aynı gün iki kahve) silinmez, iki ekstrede tekrar eden işlem çift sayılmaz."""
    from collections import Counter, defaultdict
    gorulen, adim1 = set(), []
    for t in txs:
        if t.get("kaynak_id") and t.get("sira") is not None:
            k = (t["kaynak_id"], t["sira"])
            if k in gorulen:
                continue
            gorulen.add(k)
        adim1.append(t)
    def anahtar(t):
        # aynı gün, aynı işyeri, aynı tutar AMA farklı kart: iki ayrı ödemedir
        return (t.get("date"), t.get("merchant"), t.get("amount"), t.get("currency", "TRY"), t.get("card"))
    sayim = defaultdict(Counter)
    for t in adim1:
        sayim[anahtar(t)][t.get("kaynak_id") or t.get("kaynak") or ""] += 1
    hak = {k: max(c.values()) for k, c in sayim.items()}
    uniq = []
    for t in adim1:
        k = anahtar(t)
        if hak[k] > 0:
            hak[k] -= 1
            uniq.append(t)
    uniq.sort(key=lambda t: t.get("date") or "")
    return uniq

def _tl_cevir(tutar, para, rates):
    """Döviz tutarını TCMB kuruyla TL'ye çevirir. Kur yoksa None (yanlış TL gösterilmez)."""
    if tutar is None:
        return None, None
    para = "TRY" if para in (None, "TL") else para
    if para == "TRY":
        return round(float(tutar), 2), 1.0
    kur = rates.get(para)
    if not isinstance(kur, (int, float)) or kur <= 0:
        return None, None
    return round(float(tutar) * kur, 2), float(kur)

def _kur_bilgisi(rates):
    return {"kaynak": rates.get("kaynak"), "tarih": rates.get("tarih"), "guncel": rates.get("guncel", False),
            **{c: rates.get(c) for c in ("USD", "EUR", "GBP") if isinstance(rates.get(c), (int, float))}}

def _ozet(uniq, subs, rates):
    """Ekstre sonuç ekranındaki 6 özet kart. Dövizli tutarlar TCMB kuruyla TL'ye çevrilerek toplanır;
    kuru bulunamayan para birimleri TL toplamına KATILMAZ, ayrıca listelenir."""
    abonelik = {(s.get("grup", s["merchant"]), s.get("card")) for s in subs}
    toplam = abone_top = diger = 0.0
    cevrilemeyen, orijinal = {}, {}
    abone_islem = 0
    for t in uniq:
        para = t.get("currency") or "TRY"
        orijinal[para] = round(orijinal.get(para, 0.0) + float(t["amount"]), 2)
        tl = t.get("tl_karsilik")
        abone_mi = (recurring.group_key(t), t.get("card")) in abonelik
        t["abonelik_mi"] = abone_mi
        abone_islem += abone_mi
        if tl is None:
            cevrilemeyen[para] = round(cevrilemeyen.get(para, 0.0) + float(t["amount"]), 2)
            continue
        toplam += tl
        if abone_mi:
            abone_top += tl
        else:
            diger += tl
    kaynaklar = {t.get("kaynak_id") or t.get("kaynak") for t in uniq if t.get("kaynak_id") or t.get("kaynak")}
    return {
        "toplam_harcama_tl": round(toplam, 2),
        "ekstre_sayisi": len(kaynaklar),
        "islem_sayisi": len(uniq),
        "abonelik_sayisi": len(subs),
        "abonelik_islem_sayisi": abone_islem,
        "abonelik_toplami_tl": round(abone_top, 2),
        "diger_toplam_tl": round(diger, 2),
        "para_birimi_toplamlari": orijinal,      # dönüştürülmemiş, her para birimi kendi içinde
        "cevrilemeyen": cevrilemeyen,            # kur bulunamadığı için TL toplamına katılmayanlar
        "kur": _kur_bilgisi(rates),
    }

def _kartlari_birlestir(txs):
    """OCR kart numarasının bir hanesini yanlış okuduysa (2437 / 2487) aynı bankadaki
    tek hanesi farklı kartlar, en sık görülen karta bağlanır."""
    from collections import Counter
    sayim = Counter(t.get("card") for t in txs if t.get("card") and "••••" in t["card"])
    harita = {}
    for kart, n in sayim.items():
        banka, son4 = kart.rsplit(" •••• ", 1)
        for diger, m in sayim.most_common():
            if diger == kart or m <= n:
                continue
            b2, s2 = diger.rsplit(" •••• ", 1)
            if b2 == banka and sum(a != b for a, b in zip(son4, s2)) == 1:
                harita[kart] = diger
                break
    for t in txs:
        if t.get("card") in harita:
            t["card"] = harita[t["card"]]
    return txs

def _analyze(txs, months_ahead):
    txs = [t for t in txs if not belge.ozet_satiri_mi(t)]   # dönem/toplam satırları
    girdi = len(txs)
    uniq = _dedupe(_kartlari_birlestir(txs))
    rates = current_rates()
    for t in uniq:
        t.setdefault("gorunen_ad", gorunen_ad(t.get("merchant") or "", t.get("merchant_raw") or ""))
        t["tl_karsilik"], t["kur"] = _tl_cevir(t.get("amount"), t.get("currency"), rates)
    subs = recurring.detect(uniq)
    # gösterilen ad ("Apple Servisleri") işlemlerdeki eşleşme adından ("iCloud") farklı olabilir
    adlar = {s["merchant"] for s in subs} | {s.get("grup", s["merchant"]) for s in subs}
    fcast = _forecast_for(uniq, adlar, months_ahead)
    # Gelecek aylar: aktif aboneliklerin ödeme takvimi (haftalık/aylık/3 aylık/yıllık)
    # üzerinden hangi ayda kaç ödeme düşeceği hesaplanır; dövizliler güncel kurla TL'ye.
    if fcast.get("forecast"):
        rates = fcast.get("kurlar", {})
        sched = fc.schedule_projection(
            [s for s in subs if s["active"]], [p["month"] for p in fcast["forecast"]], rates)
        series = {p["month"]: p["total"] for p in fcast["forecast"]}
        fcast["zaman_serisi_tahmini"] = [{"month": m, "total": v} for m, v in series.items()]
        fcast["zaman_serisi_modeli"] = fcast.get("model")
        for p in fcast["forecast"]:
            p["total"] = sched[p["month"]]
        # Kısa seride (geriye dönük test yok) ya da abonelik takvimi testte daha iyiyse
        # takvime dayalı tahmin kullanılır; ödeme günü ve dönemi bilindiği için daha doğrudur.
        fcast["model"] = "abonelik_bazli"
    for c in subs:
        c["last_amount_tl"], c["kur"] = _tl_cevir(c.get("last_amount"), c.get("currency"), rates)
        c["average_amount_tl"], _ = _tl_cevir(c.get("average_amount"), c.get("currency"), rates)
        c["kur_tarihi"] = rates.get("tarih") if c.get("currency") not in ("TRY", "TL", None) else None
    kartlar = sorted({t["card"] for t in uniq if t.get("card")})
    ozet = _ozet(uniq, subs, rates)
    ozet["mukerrer_atilan"] = girdi - len(uniq)
    return {"transactions": uniq, "subscriptions": subs, "forecast": fcast, "kartlar": kartlar, "ozet": ozet}

class RawTxList(BaseModel):
    transactions: List[dict]
    months_ahead: int = 3

@router.post("/islem-analiz")
def islem_analiz(body: RawTxList):
    """Daha önce okunmuş işlemleri (birden çok yüklemenin birleşimi) yeniden analiz eder."""
    txs = [t for t in body.transactions if t.get("date") and t.get("amount") is not None]
    return _analyze(txs, body.months_ahead)

@router.post("/tespit")
def tespit(body: TxList):
    return {"subscriptions": recurring.detect([t.model_dump() for t in body.transactions])}

@router.post("/tahmin")
def tahmin(body: TxList):
    txs = [t.model_dump() for t in body.transactions]
    return _forecast_for(txs, None, body.months_ahead)
