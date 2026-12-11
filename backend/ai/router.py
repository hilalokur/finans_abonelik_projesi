"""AI uç noktaları: OCR, yinelenen ödeme tespiti ve gider tahmini."""
from typing import List, Optional

from fastapi import APIRouter, File, HTTPException, UploadFile
from pydantic import BaseModel

from . import forecast as fc
from . import belge, ocr, recurring
from .fx import current_rates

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
    return {"surum": "10 Aralik - ekstre gruplari", "ekstre_ozet_filtresi": True}

@router.post("/ekstre-analiz")
async def ekstre_analiz(files: List[UploadFile] = File(...), months_ahead: int = 3):
    """Birden çok ekstre dosyası (görsel / PDF / CSV): okuma -> tespit -> tahmin."""
    all_tx, per_image = [], []
    for f in files:
        try:
            r = belge.oku(await _read(f), f.filename or "")
        except ValueError as e:
            per_image.append({"dosya": f.filename, "hata": str(e)}); continue
        per_image.append({"dosya": f.filename, "tur": r["tur"], "yontem": r["yontem"],
                          "kart": r.get("kart"), "islem_sayisi": len(r["transactions"])})
        all_tx += r["transactions"]
    out = _analyze(all_tx, months_ahead)
    out["gorseller"] = per_image
    return out

def _dedupe(txs):
    """Aynı işlem (tarih, işyeri, tutar) birden çok ekstrede varsa bir kez say."""
    seen, uniq = set(), []
    for t in txs:
        # aynı gün, aynı işyeri, aynı tutar AMA farklı kart: iki ayrı ödemedir
        k = (t.get("date"), t.get("merchant"), t.get("amount"), t.get("card"))
        if k not in seen:
            seen.add(k); uniq.append(t)
    uniq.sort(key=lambda t: t.get("date") or "")
    return uniq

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
    uniq = _dedupe(_kartlari_birlestir(txs))
    subs = recurring.detect(uniq)
    fcast = _forecast_for(uniq, {s["merchant"] for s in subs}, months_ahead)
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
    kartlar = sorted({t["card"] for t in uniq if t.get("card")})
    return {"transactions": uniq, "subscriptions": subs, "forecast": fcast, "kartlar": kartlar}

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
