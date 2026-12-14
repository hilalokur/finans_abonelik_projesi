"""backend/.env dosyasındaki ayarları (SMTP şifresi vb.) ortam değişkenlerine yükler.

- Şifreler kaynak koduna yazılmaz; .env dosyası .gitignore ile GitHub'a yüklenmez.
- Biçim: her satırda ANAHTAR=değer. '#' ile başlayan satırlar yorumdur.
- Ortamda zaten tanımlı bir değişkenin üzerine yazılmaz (Render gibi sunucularda
  panelden girilen değerler önceliklidir).
Ek paket (python-dotenv) gerektirmez.
"""
import os
from pathlib import Path

ENV_YOLU = Path(__file__).resolve().parent.parent / ".env"


def env_yukle(yol: Path | str | None = None) -> int:
    """Dosyadaki değişkenleri yükler; yüklenen değişken sayısını döner."""
    yol = Path(yol) if yol else ENV_YOLU
    if not yol.is_file():
        return 0
    sayi = 0
    for satir in yol.read_text(encoding="utf-8-sig").splitlines():
        satir = satir.strip()
        if not satir or satir.startswith("#") or "=" not in satir:
            continue
        if satir.lower().startswith("export "):
            satir = satir[7:].strip()
        anahtar, deger = satir.split("=", 1)
        anahtar, deger = anahtar.strip(), deger.strip()
        if len(deger) >= 2 and deger[0] == deger[-1] and deger[0] in "\"'":
            deger = deger[1:-1]
        elif " #" in deger:  # satır sonu yorumu
            deger = deger.split(" #", 1)[0].rstrip()
        if anahtar and anahtar not in os.environ:
            os.environ[anahtar] = deger
            sayi += 1
    return sayi
