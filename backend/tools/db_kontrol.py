"""SQL Server bağlantı tanısı: backend neden SQLite'a geçiyor? (08001 vb.)

Çalıştırma (backend klasöründe, Windows):
    python tools/db_kontrol.py

Yaptıkları (hiçbir şeyi değiştirmez, veritabanı oluşturmaz):
  1. .env dosyasını okur, DB_MODE ve DB_CONNECTION_STRING'i gösterir (şifre gizlenir).
  2. pyodbc ve kurulu ODBC sürücülerini listeler.
  3. Windows'ta SQL Server ve SQL Server Browser hizmetlerinin durumunu sorar (sc query).
  4. Önce .env'deki bağlantıyı, sonra yaygın adresleri (localhost\\SQLEXPRESS, .\\SQLEXPRESS,
     (localdb)\\MSSQLLocalDB, localhost, 127.0.0.1,1433) kurulu her sürücüyle Windows kimlik
     doğrulamasıyla dener.
  5. Çalışan ilk bağlantı için .env'e yazılacak DB_CONNECTION_STRING satırını önerir.
"""
import os
import re
import subprocess
import sys
from pathlib import Path

KOK = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(KOK))
from hesap.ortam import env_yukle  # noqa: E402

yuklenen = env_yukle()

IPUCU = {
    "08001": "Sunucuya ulaşılamadı. SERVER= adı/örnek adı yanlış olabilir, SQL Server hizmeti kapalı olabilir, "
             "adlı örnek (\\SQLEXPRESS) için 'SQL Server Browser' hizmeti kapalı olabilir ya da TCP/IP kapalıdır. "
             "Sürücü 18'de sertifika hatası da 08001 verir (TrustServerCertificate=yes gerekir).",
    "IM002": "Bu ODBC sürücüsü kurulu değil.",
    "28000": "Oturum açma reddedildi: Windows kullanıcınızın SQL Server'da yetkisi yok ya da kullanıcı/şifre yanlış.",
    "HYT00": "Zaman aşımı: sunucu yanıt vermedi (güvenlik duvarı / yanlış port).",
    "42000": "Veritabanına erişim reddedildi ya da veritabanı yok.",
}


def gizle(s: str) -> str:
    return re.sub(r"(PWD|Password)=([^;]*)", r"\1=****", s, flags=re.I)


def kod(e) -> str:
    return str(e.args[0]) if getattr(e, "args", None) else type(e).__name__


print("=" * 70)
print(f".env: {'bulundu' if (KOK / '.env').is_file() else 'YOK'} ({yuklenen} değişken yüklendi)")
print(f"DB_MODE = {os.environ.get('DB_MODE') or '(boş: önce SQL Server, olmazsa SQLite)'}")
ayar = os.environ.get("DB_CONNECTION_STRING", "").strip().strip("\"'")
print(f"DB_CONNECTION_STRING = {gizle(ayar) if ayar else '(boş: varsayılan localhost\\\\SQLEXPRESS / ODBC Driver 17)'}")
print("=" * 70)

try:
    import pyodbc
except ImportError:
    print("[1] pyodbc KURULU DEĞİL -> 'pip install pyodbc' çalıştırın. Bu yüzden backend SQLite kullanıyor.")
    sys.exit(1)

suruculer = [d for d in pyodbc.drivers() if "SQL Server" in d]
print(f"[1] pyodbc {getattr(pyodbc, 'version', '')} kurulu. SQL Server sürücüleri: {suruculer or 'YOK'}")
if not suruculer:
    print("    -> 'ODBC Driver 18 for SQL Server' (veya 17) kurun: "
          "https://learn.microsoft.com/sql/connect/odbc/download-odbc-driver-for-sql-server")
    sys.exit(1)

if os.name == "nt":
    print("[2] Windows hizmetleri:")
    try:
        cikti = subprocess.run(["sc", "query", "type=", "service", "state=", "all"], capture_output=True,
                               text=True, timeout=15, errors="ignore").stdout
        hizmetler = re.findall(r"SERVICE_NAME:\s*(\S+).*?STATE\s*:\s*\d+\s+(\w+)", cikti, re.S)
        ilgili = [(a, d) for a, d in hizmetler if a.upper().startswith(("MSSQL", "SQLBROWSER"))]
        for a, d in ilgili:
            print(f"    {a:28s} {d}")
        if not any(a.upper().startswith("MSSQL") for a, _ in ilgili):
            print("    SQL Server hizmeti bulunamadı: bu bilgisayarda SQL Server kurulu olmayabilir "
                  "(LocalDB ayrı denenir).")
        for a, d in ilgili:
            if a.upper().startswith("MSSQL$") and d != "RUNNING":
                print(f"    -> {a} çalışmıyor. 'services.msc' içinden başlatın.")
            if a.upper() == "SQLBROWSER" and d != "RUNNING":
                print("    -> SQL Server Browser kapalı: adlı örneklere (\\SQLEXPRESS) bağlanmak için "
                      "başlatın ya da SERVER=localhost,PORT şeklinde port yazın.")
    except Exception as e:  # sc yoksa ya da yetki yoksa
        print(f"    hizmetler sorgulanamadı ({e})")
else:
    print("[2] Windows değil: hizmet kontrolü atlandı.")


_aciklanan = set()


def dene(baglanti: str) -> bool:
    try:
        con = pyodbc.connect(baglanti, timeout=4)
    except pyodbc.Error as e:
        k = kod(e)
        mesaj = str(e.args[1] if len(e.args) > 1 else e)[:200]
        aciklama = "" if k in _aciklanan else IPUCU.get(k, "")
        _aciklanan.add(k)
        print(f"    HATA [{k}] {mesaj}" + (f"\n           -> {aciklama}" if aciklama else ""))
        return False
    try:
        cur = con.cursor()
        sunucu = cur.execute("SELECT @@SERVERNAME, CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(50))").fetchone()
        db_var = cur.execute("SELECT DB_ID('FinansAbonelikDB')").fetchone()[0] is not None
        print(f"    TAMAM: sunucu={sunucu[0]} sürüm={sunucu[1]} | FinansAbonelikDB "
              f"{'var' if db_var else 'yok (backend ilk bağlantıda oluşturur)'}")
    finally:
        con.close()
    return True


print("[3] .env'deki bağlantı:")
if ayar:
    if dene(ayar):
        print("\nSONUÇ: .env'deki bağlantı çalışıyor. Backend'i yeniden başlatın; açılışta "
              "'SQL Server yok' yazmamalı. Kontrol: http://localhost:8000/hesap/saglik ('veritabani' alanı)")
        sys.exit(0)
else:
    print("    (tanımlı değil)")

print("[4] Yaygın adresler deneniyor (Windows kimlik doğrulaması):")
sunucular = [r"localhost\SQLEXPRESS", r".\SQLEXPRESS", r"(localdb)\MSSQLLocalDB", "localhost", "127.0.0.1,1433"]
odbc = sorted([d for d in suruculer if "ODBC Driver" in d], reverse=True) or suruculer
for sunucu in sunucular:
    for surucu in odbc:
        b = (f"DRIVER={{{surucu}}};SERVER={sunucu};DATABASE=master;Trusted_Connection=yes;"
             + ("TrustServerCertificate=yes;" if "18" in surucu else ""))
        print(f"  - {sunucu}  /  {surucu}")
        if dene(b):
            oneri = b.replace("DATABASE=master", "DATABASE=FinansAbonelikDB")
            print("\nSONUÇ: Çalışan bağlantı bulundu. backend\\.env dosyasına şu satırı yazın:\n")
            print(f"DB_CONNECTION_STRING={oneri}")
            print("\nSonra backend'i yeniden başlatın. SQLite desteği kaldırılmadı; SQL Server'a "
                  "ulaşılamazsa backend yine SQLite'a geçer (DB_MODE=mssql yazarsanız geçmez, hata verir).")
            sys.exit(0)
        break  # aynı sunucu için diğer sürücüler aynı sonucu verir; ilk hata yeterli

print("\nSONUÇ: Hiçbir SQL Server adresine bağlanılamadı. Backend SQLite (yerel dosya) ile çalışmaya devam eder.\n"
      "Kontrol listesi:\n"
      "  1) SQL Server Configuration Manager -> SQL Server Services: 'SQL Server (SQLEXPRESS)' Running mi?\n"
      "  2) Adlı örnek kullanıyorsanız 'SQL Server Browser' Running mi?\n"
      "  3) SQL Server Network Configuration -> Protocols for SQLEXPRESS -> TCP/IP: Enabled mi?\n"
      "  4) SSMS'te bağlandığınız 'Server name' ne ise SERVER= kısmına aynen onu yazın.")
sys.exit(1)
