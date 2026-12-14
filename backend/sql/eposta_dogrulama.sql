-- E-posta doğrulama alanları (SQL Server)
-- Backend ilk bağlandığında bu değişiklikleri KENDİSİ de yapar (hesap/db.py);
-- bu dosya SSMS'te elle uygulamak veya değişikliği görmek isteyenler içindir.
-- Tekrar çalıştırmak güvenlidir: sütun zaten varsa atlanır, veri silinmez.
--
-- Mevcut kullanıcılar bu özellikten önce kayıt olduğu için DOĞRULANMIŞ (1) sayılır.
-- Yeni e-posta/şifre kayıtları backend tarafından 0 olarak eklenir; kod doğrulanınca 1 olur.
-- Doğrulama kodu açık metin olarak SAKLANMAZ: yalnızca HMAC-SHA256 özeti tutulur.

USE FinansAbonelikDB;
GO

IF COL_LENGTH('dbo.Kullanicilar', 'EpostaDogrulandi') IS NULL
    ALTER TABLE dbo.Kullanicilar ADD EpostaDogrulandi BIT NOT NULL
        CONSTRAINT DF_Kullanicilar_EpostaDogrulandi DEFAULT 1 WITH VALUES;   -- 1 = doğrulanmış
GO
IF COL_LENGTH('dbo.Kullanicilar', 'EpostaDogrulamaTarihi') IS NULL
    ALTER TABLE dbo.Kullanicilar ADD EpostaDogrulamaTarihi DATETIME2 NULL;  -- doğrulandığı an
GO
IF COL_LENGTH('dbo.Kullanicilar', 'DogrulamaKodOzeti') IS NULL
    ALTER TABLE dbo.Kullanicilar ADD DogrulamaKodOzeti NVARCHAR(100) NULL;  -- kodun HMAC özeti
GO
IF COL_LENGTH('dbo.Kullanicilar', 'DogrulamaSonGecerlilik') IS NULL
    ALTER TABLE dbo.Kullanicilar ADD DogrulamaSonGecerlilik NVARCHAR(30) NULL; -- gönderimden 5 dk sonra
GO
IF COL_LENGTH('dbo.Kullanicilar', 'DogrulamaDeneme') IS NULL
    ALTER TABLE dbo.Kullanicilar ADD DogrulamaDeneme INT NOT NULL
        CONSTRAINT DF_Kullanicilar_DogrulamaDeneme DEFAULT 0 WITH VALUES;   -- hatalı deneme (en fazla 5)
GO
IF COL_LENGTH('dbo.Kullanicilar', 'DogrulamaSonGonderim') IS NULL
    ALTER TABLE dbo.Kullanicilar ADD DogrulamaSonGonderim NVARCHAR(30) NULL; -- 60 sn tekrar gönderim sınırı
GO
IF COL_LENGTH('dbo.Kullanicilar', 'YeniEposta') IS NULL
    ALTER TABLE dbo.Kullanicilar ADD YeniEposta NVARCHAR(200) NULL;      -- e-posta değişikliği onayı
GO

-- Kontrol:
-- SELECT Id, Eposta, EpostaDogrulandi, EpostaDogrulamaTarihi, DogrulamaDeneme FROM dbo.Kullanicilar;
