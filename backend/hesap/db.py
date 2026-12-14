"""Veritabanı bağlantısı ve tabloların otomatik oluşturulması.

Önce SQL Server denenir (DB_CONNECTION_STRING ortam değişkeni; varsayılan
localhost\\SQLEXPRESS, FinansAbonelikDB). SQL Server kurulu değilse veya
bağlanılamazsa, kurulum gerektirmeyen yerel SQLite dosyasına
(backend/yerel_veritabani.db) geçilir. Aynı tablolar ve sorgular kullanılır.

DB_MODE=mssql  → yalnızca SQL Server (bağlanamazsa hata)
DB_MODE=sqlite → yalnızca SQLite
"""
import logging
import os
import re
import sqlite3
from pathlib import Path

try:
    import pyodbc
except ImportError:  # sürücü kurulu değilse sunucu yine açılır, hata isteğe dönülür
    pyodbc = None

VARSAYILAN_BAGLANTI = (
    "DRIVER={ODBC Driver 17 for SQL Server};"
    "SERVER=localhost\\SQLEXPRESS;"
    "DATABASE=FinansAbonelikDB;"
    "Trusted_Connection=yes;"
)
BAGLANTI = os.environ.get("DB_CONNECTION_STRING", VARSAYILAN_BAGLANTI).strip().strip('"\'')


def _surucuyu_uyarla(baglanti: str) -> str:
    """Bağlantı cümlesindeki ODBC sürücüsü bilgisayarda yoksa kurulu olan SQL Server
    sürücüsüne geçer (ör. yalnızca 'ODBC Driver 18' kuruluysa). Sürücü 18 varsayılan olarak
    şifreli bağlanır; yerel SQL Express'in kendi imzalı sertifikası için
    TrustServerCertificate=yes eklenir (yoksa 08001 'certificate chain' hatası alınır)."""
    if pyodbc is None:
        return baglanti
    m = re.search(r"DRIVER=\{([^}]*)\}", baglanti, re.I)
    try:
        kurulu = [d for d in pyodbc.drivers() if "SQL Server" in d]
    except Exception:
        return baglanti
    if m and m.group(1) not in kurulu and kurulu:
        odbc = [d for d in kurulu if re.search(r"ODBC Driver \d+", d)]
        yeni = max(odbc, key=lambda d: int(re.search(r"\d+", d).group())) if odbc else kurulu[0]
        _log.warning("ODBC sürücüsü '%s' kurulu değil, '%s' kullanılıyor.", m.group(1), yeni)
        baglanti = baglanti.replace(m.group(0), "DRIVER={" + yeni + "}")
        m = re.search(r"DRIVER=\{([^}]*)\}", baglanti, re.I)
    if m and "18" in m.group(1) and not re.search(r"TrustServerCertificate", baglanti, re.I):
        baglanti = baglanti.rstrip(";") + ";TrustServerCertificate=yes;"
    return baglanti

TABLOLAR = [
    """
    IF OBJECT_ID('dbo.Kullanicilar', 'U') IS NULL
    CREATE TABLE dbo.Kullanicilar (
        Id INT IDENTITY(1,1) PRIMARY KEY,
        AdSoyad NVARCHAR(120) NOT NULL,
        Eposta NVARCHAR(200) NOT NULL UNIQUE,
        SifreHash NVARCHAR(300) NOT NULL,
        OlusturmaTarihi DATETIME2 NOT NULL DEFAULT SYSDATETIME()
    )
    """,
    """
    IF OBJECT_ID('dbo.KullaniciAbonelikleri', 'U') IS NULL
    CREATE TABLE dbo.KullaniciAbonelikleri (
        KullaniciId INT NOT NULL REFERENCES dbo.Kullanicilar(Id) ON DELETE CASCADE,
        AbonelikId NVARCHAR(80) NOT NULL,
        AbonelikAdi NVARCHAR(120) NOT NULL,
        Kategori NVARCHAR(60) NULL,
        Ucret DECIMAL(12,2) NOT NULL,
        ParaBirimi NVARCHAR(10) NOT NULL,
        YenilemePeriyodu NVARCHAR(30) NOT NULL,
        SonrakiOdeme DATE NULL,
        Aktif BIT NOT NULL DEFAULT 1,
        Veri NVARCHAR(MAX) NOT NULL,
        GuncellemeTarihi DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
        PRIMARY KEY (KullaniciId, AbonelikId)
    )
    """,
    """
    IF OBJECT_ID('dbo.KullanimAnketi', 'U') IS NULL
    CREATE TABLE dbo.KullanimAnketi (
        KullaniciId INT NOT NULL REFERENCES dbo.Kullanicilar(Id) ON DELETE CASCADE,
        AbonelikId NVARCHAR(80) NOT NULL,
        Ay CHAR(7) NOT NULL,
        Siklik NVARCHAR(20) NOT NULL,
        Deger NVARCHAR(20) NOT NULL,
        CevapTarihi DATETIME2 NOT NULL,
        PRIMARY KEY (KullaniciId, AbonelikId, Ay)
    )
    """,
    """
    IF OBJECT_ID('dbo.SifreSifirlama', 'U') IS NULL
    CREATE TABLE dbo.SifreSifirlama (
        Eposta NVARCHAR(200) NOT NULL PRIMARY KEY,
        KodOzeti NVARCHAR(100) NOT NULL,
        SonGecerlilik NVARCHAR(30) NOT NULL,
        Deneme INT NOT NULL DEFAULT 0,
        OlusturmaTarihi NVARCHAR(30) NOT NULL
    )
    """,
    # --- E-posta doğrulama alanları (sql/eposta_dogrulama.sql ile aynı) -------------
    # Mevcut kullanıcılar bu özellikten önce kayıt olduğu için doğrulanmış (1) sayılır;
    # yeni kayıtlar INSERT'te açıkça 0 ile eklenir.
    """
    IF COL_LENGTH('dbo.Kullanicilar', 'EpostaDogrulandi') IS NULL
    ALTER TABLE dbo.Kullanicilar ADD EpostaDogrulandi BIT NOT NULL
        CONSTRAINT DF_Kullanicilar_EpostaDogrulandi DEFAULT 1 WITH VALUES
    """,
    """
    IF COL_LENGTH('dbo.Kullanicilar', 'EpostaDogrulamaTarihi') IS NULL
    ALTER TABLE dbo.Kullanicilar ADD EpostaDogrulamaTarihi DATETIME2 NULL
    """,
    """
    IF COL_LENGTH('dbo.Kullanicilar', 'DogrulamaKodOzeti') IS NULL
    ALTER TABLE dbo.Kullanicilar ADD DogrulamaKodOzeti NVARCHAR(100) NULL
    """,
    """
    IF COL_LENGTH('dbo.Kullanicilar', 'DogrulamaSonGecerlilik') IS NULL
    ALTER TABLE dbo.Kullanicilar ADD DogrulamaSonGecerlilik NVARCHAR(30) NULL
    """,
    """
    IF COL_LENGTH('dbo.Kullanicilar', 'DogrulamaDeneme') IS NULL
    ALTER TABLE dbo.Kullanicilar ADD DogrulamaDeneme INT NOT NULL
        CONSTRAINT DF_Kullanicilar_DogrulamaDeneme DEFAULT 0 WITH VALUES
    """,
    """
    IF COL_LENGTH('dbo.Kullanicilar', 'DogrulamaSonGonderim') IS NULL
    ALTER TABLE dbo.Kullanicilar ADD DogrulamaSonGonderim NVARCHAR(30) NULL
    """,
    # E-posta değişikliği: onay bekleyen yeni adres (kod bu adrese gider)
    """
    IF COL_LENGTH('dbo.Kullanicilar', 'YeniEposta') IS NULL
    ALTER TABLE dbo.Kullanicilar ADD YeniEposta NVARCHAR(200) NULL
    """,
]


class VeritabaniHatasi(RuntimeError):
    pass


SQLITE_YOLU = Path(
    os.environ.get(
        "SQLITE_PATH", Path(__file__).resolve().parent.parent / "yerel_veritabani.db"
    )
)

SQLITE_TABLOLAR = """
CREATE TABLE IF NOT EXISTS Kullanicilar (
    Id INTEGER PRIMARY KEY AUTOINCREMENT,
    AdSoyad TEXT NOT NULL,
    Eposta TEXT NOT NULL UNIQUE,
    SifreHash TEXT NOT NULL,
    OlusturmaTarihi TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS KullaniciAbonelikleri (
    KullaniciId INTEGER NOT NULL REFERENCES Kullanicilar(Id) ON DELETE CASCADE,
    AbonelikId TEXT NOT NULL,
    AbonelikAdi TEXT NOT NULL,
    Kategori TEXT,
    Ucret REAL NOT NULL,
    ParaBirimi TEXT NOT NULL,
    YenilemePeriyodu TEXT NOT NULL,
    SonrakiOdeme TEXT,
    Aktif INTEGER NOT NULL DEFAULT 1,
    Veri TEXT NOT NULL,
    GuncellemeTarihi TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (KullaniciId, AbonelikId)
);
CREATE TABLE IF NOT EXISTS KullanimAnketi (
    KullaniciId INTEGER NOT NULL REFERENCES Kullanicilar(Id) ON DELETE CASCADE,
    AbonelikId TEXT NOT NULL,
    Ay TEXT NOT NULL,
    Siklik TEXT NOT NULL,
    Deger TEXT NOT NULL,
    CevapTarihi TEXT NOT NULL,
    PRIMARY KEY (KullaniciId, AbonelikId, Ay)
);
CREATE TABLE IF NOT EXISTS SifreSifirlama (
    Eposta TEXT NOT NULL PRIMARY KEY,
    KodOzeti TEXT NOT NULL,
    SonGecerlilik TEXT NOT NULL,
    Deneme INTEGER NOT NULL DEFAULT 0,
    OlusturmaTarihi TEXT NOT NULL
);
"""

_log = logging.getLogger("hesap.db")
_mod: str | None = None  # "mssql" veya "sqlite"; ilk başarılı bağlantıda belirlenir


def mod() -> str | None:
    return _mod


SQLITE_DOGRULAMA_ALANLARI = [
    # (sütun, tanım) — mevcut kullanıcılar doğrulanmış (1) sayılır
    ("EpostaDogrulandi", "INTEGER NOT NULL DEFAULT 1"),
    ("EpostaDogrulamaTarihi", "TEXT"),
    ("DogrulamaKodOzeti", "TEXT"),
    ("DogrulamaSonGecerlilik", "TEXT"),
    ("DogrulamaDeneme", "INTEGER NOT NULL DEFAULT 0"),
    ("DogrulamaSonGonderim", "TEXT"),
    ("YeniEposta", "TEXT"),          # e-posta değişikliğinde onay bekleyen yeni adres
]


def _sqlite_goc(con):
    """Eski SQLite dosyalarına e-posta doğrulama sütunlarını ekler (veri kaybı olmaz)."""
    mevcut = {r[1] for r in con.execute("PRAGMA table_info(Kullanicilar)")}
    for sutun, tanim in SQLITE_DOGRULAMA_ALANLARI:
        if sutun not in mevcut:
            con.execute(f"ALTER TABLE Kullanicilar ADD COLUMN {sutun} {tanim}")


def _sqlite_baglan():
    global _mod
    con = sqlite3.connect(SQLITE_YOLU, timeout=10)
    con.execute("PRAGMA foreign_keys = ON")
    if _mod != "sqlite":
        con.executescript(SQLITE_TABLOLAR)
        _sqlite_goc(con)
        con.commit()
        _mod = "sqlite"
    return con


def _veritabani_adi(baglanti: str) -> str | None:
    m = re.search(r"DATABASE=([^;]+)", baglanti, re.I)
    return m.group(1).strip() if m else None


_hazir = False


def baglan():
    """Bağlantı açar. İlk çağrıda hangi veritabanının kullanılacağını seçer
    ve tablolar yoksa oluşturur."""
    istenen = os.environ.get("DB_MODE", "").lower()
    if istenen == "sqlite" or _mod == "sqlite":
        return _sqlite_baglan()
    try:
        return _mssql_baglan()
    except VeritabaniHatasi as e:
        if istenen == "mssql":
            raise
        _log.warning("SQL Server kullanılamıyor (%s). SQLite'a geçiliyor: %s", e, SQLITE_YOLU)
        print(f"[hesap] SQL Server yok, yerel SQLite kullanılıyor: {SQLITE_YOLU}")
        return _sqlite_baglan()


def _mssql_baglan():
    global _hazir, _mod
    if pyodbc is None:
        raise VeritabaniHatasi(
            "pyodbc kurulu değil. 'pip install pyodbc' çalıştırın ve "
            "ODBC Driver 17 for SQL Server'ın kurulu olduğundan emin olun."
        )
    global BAGLANTI
    BAGLANTI = _surucuyu_uyarla(BAGLANTI)
    if not _hazir:
        _veritabanini_olustur()
    try:
        con = pyodbc.connect(BAGLANTI, timeout=5)
    except pyodbc.Error as e:
        kod = e.args[0] if e.args else ""
        ipucu = {
            "08001": "SQL Server örneğine ulaşılamadı: sunucu/örnek adı (SERVER=), SQL Server hizmetinin "
                     "çalıştığı, SQL Server Browser hizmeti ve TCP/IP ayarı kontrol edilmeli. "
                     "Tanı için: python tools/db_kontrol.py",
            "IM002": "ODBC sürücüsü bulunamadı. 'ODBC Driver 17/18 for SQL Server' kurulmalı.",
            "28000": "Oturum açma reddedildi (Windows kimlik doğrulaması ya da kullanıcı/şifre).",
            "HYT00": "Bağlantı zaman aşımına uğradı.",
        }.get(str(kod), "Tanı için: python tools/db_kontrol.py")
        raise VeritabaniHatasi(f"SQL Server'a bağlanılamadı [{kod}]: {ipucu}") from e
    if not _hazir:
        cur = con.cursor()
        for ddl in TABLOLAR:
            cur.execute(ddl)
        con.commit()
        _hazir = True
    _mod = "mssql"
    return con


def _veritabanini_olustur():
    ad = _veritabani_adi(BAGLANTI)
    if not ad or not re.fullmatch(r"[A-Za-z0-9_]+", ad):
        return
    master = re.sub(r"DATABASE=[^;]+", "DATABASE=master", BAGLANTI, flags=re.I)
    try:
        con = pyodbc.connect(master, autocommit=True, timeout=5)
        con.cursor().execute(f"IF DB_ID('{ad}') IS NULL CREATE DATABASE [{ad}]")
        con.close()
    except pyodbc.Error:
        pass  # yetki yoksa asıl bağlantı hatası kullanıcıya gösterilecek
