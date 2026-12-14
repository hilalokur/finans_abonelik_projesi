"""TCMB kur kontrolü: backend TCMB kurunu alabiliyor mu, alamıyorsa neden?

Çalıştırma (backend klasöründe):  python tools/kur_kontrol.py
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import requests  # noqa: E402
from ai import fx  # noqa: E402

print("TCMB adresi:", fx.TCMB_URL)
try:
    import truststore  # noqa: F401
    print("truststore: kurulu (işletim sisteminin sertifika deposu kullanılıyor)")
except ImportError:
    print("truststore: KURULU DEĞİL (antivirüs HTTPS taraması varsa: pip install truststore)")
try:
    r = fx._from_tcmb()
    print(f"\nSONUÇ: TCMB kuru alındı. Bülten tarihi: {r['tarih']}")
    for c in fx.CURRENCIES:
        print(f"  1 {c} = {r[c]:.4f} TL")
except Exception as e:
    print("\nSONUÇ: TCMB kuru ALINAMADI.")
    print("  Neden:", fx._hata_aciklamasi(e))
    print("  Ayrıntı:", type(e).__name__, str(e)[:200])
    sys.exit(1)
