"""Kur testi (ağa çıkmaz; TCMB yanıtları taklit edilir).
Çalıştırma (backend klasöründe): python tests/test_kur.py"""
import os, sys, time
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import requests
from ai import fx

XML = """<?xml version="1.0" encoding="UTF-8"?><Tarih_Date Tarih="14.12.2026" Date="12/14/2026">
<Currency CrossOrder="0" Kod="USD" CurrencyCode="USD"><Unit>1</Unit><ForexSelling>51.3001</ForexSelling></Currency>
<Currency CrossOrder="9" Kod="EUR" CurrencyCode="EUR"><Unit>1</Unit><ForexSelling>60.1002</ForexSelling></Currency>
<Currency CrossOrder="1" Kod="GBP" CurrencyCode="GBP"><Unit>1</Unit><ForexSelling>68.5003</ForexSelling></Currency>
</Tarih_Date>"""
hatalar = 0
def kontrol(ad, k, x=""):
    global hatalar
    print(("OK   " if k else "HATA ") + ad + (f"  [{x}]" if x != "" else "")); hatalar += 0 if k else 1

class R:
    def __init__(self, code, text=""): self.status_code, self.text = code, text
    def raise_for_status(self):
        if self.status_code >= 400: raise requests.HTTPError(str(self.status_code))
    def json(self): return {"date": "2026-12-14", "rates": {"USD": 1/51.2, "EUR": 1/60.0, "GBP": 1/68.4}}

cagri = []
def sahte_get(mod):
    def get(url, **k):
        cagri.append(url)
        if "frankfurter" in url: return R(200)
        if mod == "ok": return R(200, XML)
        if mod == "ssl": raise requests.exceptions.SSLError("CERTIFICATE_VERIFY_FAILED")
        if mod == "today404": return R(404) if url.endswith("today.xml") else R(200, XML)
    return get

def sifirla(mod):
    fx._cache.update(t=0.0, rates=None); cagri.clear(); fx.requests.get = sahte_get(mod)

sifirla("ok"); r = fx.current_rates()
kontrol("TCMB'den alındı, kaynak TCMB", r.get("kaynak") == "TCMB" and r["USD"] == 51.3001 and r["tarih"] == "2026-12-14", r.get("kaynak"))
kontrol("hata alanı yok", "tcmb_hatasi" not in r)

sifirla("today404"); r = fx.current_rates()
kontrol("today.xml yoksa tarihli bülten denenir", r.get("kaynak") == "TCMB" and len(cagri) == 2, cagri[:2])

sifirla("ssl"); r = fx.current_rates()
kontrol("SSL hatasında yedeğe geçer", r.get("kaynak", "").startswith("Avrupa"), r.get("kaynak"))
kontrol("neden bildirilir (antivirüs/SSL)", "SSL" in r.get("tcmb_hatasi", ""), r.get("tcmb_hatasi"))
kontrol("SSL hatasında 6 adres boşuna denenmez", sum("tcmb" in u for u in cagri) == 1, len(cagri))

# yedekteyken 5 dk sonra TCMB yeniden denenir
fx.requests.get = sahte_get("ok"); fx._cache["t"] = time.time() - 301
r = fx.current_rates()
kontrol("5 dk sonra TCMB'ye geri döner", r.get("kaynak") == "TCMB" and "tcmb_hatasi" not in r)
fx._cache["t"] = time.time() - 1000; n = len(cagri); fx.current_rates()
kontrol("TCMB kuru 30 dk önbellekte (tekrar istek yok)", len(cagri) == n)
print("\nSONUÇ:", "tüm kontroller geçti" if hatalar == 0 else f"{hatalar} kontrol başarısız"); sys.exit(1 if hatalar else 0)
