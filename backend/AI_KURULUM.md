# AI Servisi (OCR + Yinelenen Ödeme Tespiti + Gider Tahmini)

Uygulamanın OCR ve yapay zekâ özellikleri bu Python sunucusunda çalışır. Böylece
**web (Chrome), Android emülatörü ve telefon** aynı OCR'ı kullanır. (Google ML Kit
yalnızca Android/iOS'ta çalıştığı için web'de OCR çalışmıyordu.)

## 1. Kurulum (bir kez)

**Tesseract OCR**
- Windows: https://github.com/UB-Mannheim/tesseract/wiki adresindeki kurulum dosyasını
  indir. Kurulumda *Additional language data* altında **Turkish** seçeneğini işaretle.
  Varsayılan klasöre (`C:\Program Files\Tesseract-OCR`) kurarsan başka ayar gerekmez.
- macOS: `brew install tesseract tesseract-lang`

**Python paketleri** (Python 3.10+):
```bash
cd backend
pip install -r requirements.txt
```
`prophet`, `statsmodels` ve `pyodbc` isteğe bağlıdır; kurulamazlarsa requirements.txt'den
silebilirsin, sistem onlarsız da çalışır.

## 2. Sunucuyu başlat
```bash
cd backend
uvicorn main:app --host 0.0.0.0 --port 8000
```
Tarayıcıda http://localhost:8000/docs adresinde bütün uç noktaları deneyebilirsin.

## 3. Uygulamayı çalıştır
```bash
flutter pub get
flutter run -d chrome            # web
flutter run                      # Android emülatörü
flutter run --dart-define=AI_API_URL=http://<bilgisayarın-IP-adresi>:8000   # gerçek telefon
```
Uygulamada: **OCR / Belge Tara → Ekstre görsellerini analiz et (AI)** → `backend/ornek_ekstreler`
klasöründeki 6 görseli birlikte seç. Emülatöre görsel aktarmak için dosyaları emülatör
penceresine sürükleyip bırakman yeterli.

## 4. Uç noktalar
| Uç nokta | Ne yapar |
|---|---|
| `GET /ai/saglik` | Sunucu ve modellerin durumu |
| `POST /ai/ocr` | Tek görsel → işlem satırları + fiş özeti (servis, tutar, para birimi, tarih) |
| `POST /ai/ekstre-analiz` | Birden çok ekstre → OCR + abonelik tespiti + 3 aylık tahmin |
| `POST /ai/tespit` | İşlem listesi (JSON) → yinelenen ödemeler |
| `POST /ai/tahmin` | İşlem listesi (JSON) → aylık gider tahmini |

## 5. Deneyler (sonuçları yeniden üretmek için)
```bash
python tools/sentetik_veri.py --kisi 4 --ay 12 --cikti data/sentetik                       # 48 ekstre görseli
python tools/degerlendir_ocr.py data/sentetik/gorseller --rapor raporlar/ocr_raporu.json   # OCR doğruluğu
python tools/sentetik_veri.py --kisi 300 --ay 12 --cikti data/sentetik_tespit --sadece-islem --tohum 7
python tools/egit_tespit.py data/sentetik_tespit/islemler.json                             # tespit modeli eğitimi + F1
python tools/degerlendir_tahmin.py data/sentetik_tespit/islemler.json                      # tahmin modelleri
```
Tüm veriler **sentetiktir**; gerçek kişilere ait finansal veri kullanılmamıştır. Banka
adları ve abonelik fiyatları kurgusaldır.

## 6. Yöntem özeti
- **OCR:** gri tonlama → gölge giderme → kontrast germe → eğim düzeltme → gürültü azaltma
  → Otsu ikilileştirme → Tesseract (tur+eng) → tarih/tutar/para birimi ayrıştırma →
  OCR karakter hatası düzeltme + Levenshtein tabanlı satıcı sözlüğü.
- **Tespit:** satıcı gruplarından 10 öznitelik (ödeme aralığı, tutar kararlılığı, ay içi
  gün sapması vb.) → kural tabanlı karar ve Rastgele Orman sınıflandırıcı (kişi bazında
  5 katlı çapraz doğrulama; kural ile karşılaştırma McNemar testiyle).
- **Tahmin:** naif, hareketli ortalama, Holt, (kuruluysa) ARIMA ve Prophet; en iyi model
  kayan başlangıçlı geriye dönük testte en düşük MAE'ye göre otomatik seçilir. Dövizli
  abonelikler güncel kurla TL'ye çevrilir.

## SQL Server: e-posta ile giriş ve verilerin saklanması

Kullanıcılar, abonelikler ve aylık kullanım anketi cevapları SQL Server'daki
`FinansAbonelikDB` veritabanında tutulur. Sunucu ilk istekte veritabanını ve
tabloları (`Kullanicilar`, `KullaniciAbonelikleri`, `KullanimAnketi`) kendisi
oluşturur. Elle kurmak isterseniz `sql/kurulum.sql` dosyasını SSMS'te çalıştırın.

1. SQL Server Express ve **ODBC Driver 17 for SQL Server** kurulu olmalı.
2. `pip install -r requirements.txt` (pyodbc dahil).
3. `uvicorn main:app --host 0.0.0.0 --port 8000`
4. Tarayıcıda `http://localhost:8000/hesap/saglik` → `{"durum":"ok"}` görmelisiniz.

Sunucu adınız `localhost\SQLEXPRESS` değilse bağlantı cümlesini ortam
değişkeniyle verin (PowerShell):

    $env:DB_CONNECTION_STRING="DRIVER={ODBC Driver 17 for SQL Server};SERVER=.;DATABASE=FinansAbonelikDB;Trusted_Connection=yes;"

Şifreler veritabanında açık tutulmaz (PBKDF2-SHA256 + tuz). Oturum anahtarlarını
imzalamak için ilk çalıştırmada `backend/.gizli_anahtar` dosyası oluşturulur; bu
dosyayı paylaşmayın. Uygulamadaki "Misafir olarak devam et" seçeneği sunucusuz,
örnek verilerle çalışır.

## Şifremi unuttum (e-posta ile kod)
Kullanıcı e-postasını yazar, 6 haneli kod e-postasına gelir (15 dk geçerli, 5 deneme).
Gmail ile göndermek için Google hesabında 2 adımlı doğrulamayı açıp
**Uygulama şifresi** oluşturun (myaccount.google.com → Güvenlik → Uygulama şifreleri),
sonra backend'i başlatmadan önce (PowerShell):

    $env:SMTP_USER="projeadresi@gmail.com"
    $env:SMTP_PASS="16 haneli uygulama şifresi"

Bu ayar yapılmazsa e-posta gönderilmez; kod demo için backend penceresine yazılır
(`[ŞİFRE SIFIRLAMA] ... için kod: 123456`).

### Kayıtta e-posta doğrulaması (OTP)

Uydurma ya da erişilemeyen e-postalarla hesap açılamaz:

1. `POST /hesap/kayit` (`adSoyad`, `eposta`, `sifre`): e-posta biçimi sunucuda denetlenir,
   aynı adresle ikinci hesap açılamaz. Hesap **doğrulanmamış** (`EpostaDogrulandi = 0`)
   olarak oluşturulur ve adrese 6 haneli kod gönderilir. Oturum anahtarı verilmez.
2. `POST /hesap/dogrulama/onayla` (`eposta`, `kod`): kod doğruysa hesap etkinleşir ve oturum açılır.
3. `POST /hesap/dogrulama/gonder` (`eposta`): yeni kod (en erken 60 saniyede bir).

Kurallar: kod 5 dakika geçerli, tek kullanımlık, en fazla 5 hatalı deneme; kod veritabanında
açık metin değil HMAC-SHA256 özeti olarak tutulur. Doğrulanmamış hesapla giriş 403 döner ve
uygulama doğrulama ekranını açar. Google ile girişte Google'ın `email_verified` bilgisi
sunucuda zorunlu tutulur; bu hesaplara OTP gönderilmez. Bu özellikten önce kayıt olmuş
kullanıcılar doğrulanmış sayılır.

**SMTP ayarı (.env):** `backend/.env.ornek` dosyasını `backend/.env` adıyla kopyalayıp
`SMTP_USER` ve `SMTP_PASS` (Gmail uygulama şifresi) değerlerini doldurun. `.env`
GitHub'a yüklenmez. Ayar yoksa kayıt "e-posta ayarları yapılmamış" hatası verir.
Yalnızca geliştirme için `EPOSTA_DEMO=1` kodu backend penceresine yazar; sunumda kapalı tutun.

SQL Server için değişiklik betiği: `sql/eposta_dogrulama.sql` (backend bunu ilk bağlantıda
kendisi de uygular).
