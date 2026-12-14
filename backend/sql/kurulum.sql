-- Finans Abonelik Asistanı: SQL Server kurulum betiği
-- Sunucu (uvicorn) ilk bağlandığında bu tabloları kendisi de oluşturur;
-- bu dosya SSMS'te elle kurmak veya tabloları görmek isteyenler içindir.

IF DB_ID('FinansAbonelikDB') IS NULL CREATE DATABASE FinansAbonelikDB;
GO
USE FinansAbonelikDB;
GO

IF OBJECT_ID('dbo.Kullanicilar', 'U') IS NULL
CREATE TABLE dbo.Kullanicilar (
    Id INT IDENTITY(1,1) PRIMARY KEY,
    AdSoyad NVARCHAR(120) NOT NULL,
    Eposta NVARCHAR(200) NOT NULL UNIQUE,
    SifreHash NVARCHAR(300) NOT NULL,
    OlusturmaTarihi DATETIME2 NOT NULL DEFAULT SYSDATETIME()
);
GO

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
);
GO

IF OBJECT_ID('dbo.KullanimAnketi', 'U') IS NULL
CREATE TABLE dbo.KullanimAnketi (
    KullaniciId INT NOT NULL REFERENCES dbo.Kullanicilar(Id) ON DELETE CASCADE,
    AbonelikId NVARCHAR(80) NOT NULL,
    Ay CHAR(7) NOT NULL,
    Siklik NVARCHAR(20) NOT NULL,
    Deger NVARCHAR(20) NOT NULL,
    CevapTarihi DATETIME2 NOT NULL,
    PRIMARY KEY (KullaniciId, AbonelikId, Ay)
);
GO

IF OBJECT_ID('dbo.SifreSifirlama', 'U') IS NULL
CREATE TABLE dbo.SifreSifirlama (
    Eposta NVARCHAR(200) NOT NULL PRIMARY KEY,
    KodOzeti NVARCHAR(100) NOT NULL,
    SonGecerlilik NVARCHAR(30) NOT NULL,
    Deneme INT NOT NULL DEFAULT 0,
    OlusturmaTarihi NVARCHAR(30) NOT NULL
);
GO

-- E-posta doğrulama alanları için: eposta_dogrulama.sql dosyasını çalıştırın
-- (backend ilk bağlantıda bunu otomatik de uygular).
