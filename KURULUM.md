# Akıllı Abonelik Finans Asistanı — Kurulum ve Çalıştırma

Bu klasör projenin tamamıdır: Flutter uygulaması (`lib/`) ve Python sunucusu (`backend/`).

## Özellikler
- **Google ile Giriş Yap** düğmesi (Gmail hesabıyla tek tık) ve **e-posta + şifre ile kayıt/giriş**: kullanıcılar SQL Server'da tutulur, şifreler özetlenerek (PBKDF2) saklanır.
- **Abonelikler SQL Server'da**: her kullanıcı kendi aboneliklerini görür (`KullaniciAbonelikleri` tablosu).
- **Aylık kullanım anketi**: her ay hangi aboneliği ne sıklıkla kullandığın sorulur, cevaplara göre iptal / ucuz paket / yıllık plan önerilir (`KullanimAnketi` tablosu).
- **Abonelik Asistanı (chatbot)**: ana sayfadaki "Asistan" düğmesi. Harcama, yaklaşan ödeme, iptal önerisi, belirli bir abonelik gibi soruları verilerinden yanıtlar.
- **OCR**: Yeni Abonelik ekranında "Fotoğraf çek / Galeriden" ile faturadan form doldurma.
- **Ekstre analizi**: ekran görüntüsü, banka PDF ekstresi (metinli ya da taranmış) veya
  hesap hareketleri CSV dosyası yüklenir; hepsi birleştirilip abonelikler bulunur.
- **Yinelenen ödeme tespiti ve harcama tahmini** (backend/ai).
- **Döviz kurları TCMB'den** (gösterge kurları, döviz satış; `/ai/kurlar`). TCMB'ye ulaşılamazsa
  Avrupa Merkez Bankası kuru, o da yoksa son alınan kur kullanılır.
- **Türkçe / İngilizce arayüz:** telefonun diline göre açılır; giriş ekranındaki dil düğmesi
  veya Ayarlar → Dil ile değiştirilir. Çeviriler `lib/l10n/translations.dart` dosyasındadır;
  yeni bir metin eklerken İngilizcesini de oraya ekleyin.
- "Misafir olarak devam et": sunucusuz, örnek verilerle çalışır.

## 1. Gerekenler (bir kez)
- Flutter SDK + Android Studio (Flutter eklentisi)
- Python 3.10+
- (İsteğe bağlı) SQL Server Express + **ODBC Driver 17 for SQL Server**.
  SQL Server yoksa backend otomatik olarak `backend/yerel_veritabani.db`
  (SQLite) dosyasını kullanır; hiçbir kurulum gerekmez, aynı tablolar oluşur.
- Tesseract OCR (Türkçe dil paketiyle) — yalnızca OCR için. Ayrıntı: `backend/AI_KURULUM.md`

## 2. Backend'i başlat (Terminal 1)
```
cd backend
pip install -r requirements.txt
uvicorn main:app --host 0.0.0.0 --port 8000
```
Kontrol: tarayıcıda `http://localhost:8000/hesap/saglik` → `{"durum":"ok", "veritabani": ...}`
(hangi veritabanının kullanıldığını da yazar).
Veritabanı (`FinansAbonelikDB`) ve tablolar ilk istekte otomatik oluşturulur.
Elle kurmak istersen `backend/sql/kurulum.sql` dosyasını SSMS'te çalıştır.

SQL Server adın `localhost\SQLEXPRESS` değilse (PowerShell):
```
$env:DB_CONNECTION_STRING="DRIVER={ODBC Driver 17 for SQL Server};SERVER=.;DATABASE=FinansAbonelikDB;Trusted_Connection=yes;"
```

## 3. Uygulamayı başlat (Terminal 2)
```
flutter pub get
flutter run            # açık emülatörde
flutter run -d chrome  # web'de (hocalara göstermek için)
```
Emülatör sunucuya `10.0.2.2:8000`, web `localhost:8000` üzerinden bağlanır.

## 4. Google ile giriş (bir kez ayarlanır)
Google, bir uygulamanın kendi hesabıyla giriş yapmasına izin vermek için
uygulamanın Google Cloud'da kayıtlı olmasını ister. 10 dakikalık bir iş:

1. https://console.cloud.google.com → üstten **Yeni proje** (ör. `abonelik-asistani`).
2. **API'ler ve Hizmetler → OAuth izin ekranı** → *Harici* → uygulama adı ve
   e-posta yaz → kaydet. **Test kullanıcıları** kısmına giriş yapacağın Gmail
   adreslerini ekle.
3. **Kimlik bilgileri → Kimlik bilgisi oluştur → OAuth istemci kimliği**:
   - **Web uygulaması**: *Yetkili JavaScript kaynakları* → `http://localhost:5000`
     ekle. Oluşan **İstemci kimliğini** (…apps.googleusercontent.com) kopyala.
   - **Android**: paket adı `com.finansasistani.finans_abonelik_projesi`,
     SHA-1 için Terminal'de:
     `keytool -list -v -keystore %USERPROFILE%\.android\debug.keystore -alias androiddebugkey -storepass android`
4. Kopyaladığın **Web** istemci kimliğini `lib/config/google_config.dart`
   dosyasında `defaultValue: ''` içine yapıştır.
5. (Önerilir) Backend'i başlatmadan önce aynı kimliği ver:
   `$env:GOOGLE_CLIENT_ID="xxxx.apps.googleusercontent.com"`
6. Web'de bu port ile çalıştır: `flutter run -d chrome --web-port 5000`
   Emülatörde: Play Store'lu bir emülatör kullan ve içinde Google hesabı açık olsun.

Google ile ilk girişte kullanıcı SQL Server'daki `Kullanicilar` tablosuna
otomatik eklenir.

## 5. Demo akışı
1. **Google ile Giriş Yap** ya da Kayıt ol (ad, e-posta, şifre) → giriş yap.
2. Yeni Abonelik → "Galeriden" ile `backend/ornek_ekstreler` içinden bir görsel seç ya da elle ekle.
3. Ana sayfadaki "Aylık kullanım anketi" kartı → cevapla → tasarruf önerileri.
4. "Asistan" → "Hangi aboneliği iptal etmeliyim?", "Yaklaşan ödemeler", "Netflix ne kadar?"
5. SSMS'te `KullaniciAbonelikleri` ve `KullanimAnketi` tablolarında kayıtları göster.

Not: Uygulamadaki tüm örnek veriler sentetiktir; gerçek kişisel veri kullanılmaz.

## 6. İnternette yayınlama (hocaların linkten açması için)
İki parça ayrı yayınlanır: **uygulama → Netlify**, **backend → Render** (ikisi de ücretsiz).

**A. Backend (Render.com)**
1. Bu proje GitHub'da olmalı (`render.yaml` ve `backend/Dockerfile` dahil).
2. https://render.com → GitHub ile giriş → **New → Blueprint** → bu depoyu seç → **Apply**.
3. 5-10 dakika sonra `https://abonelik-asistani-api.onrender.com` gibi bir adres verir.
   Kontrol: adresin sonuna `/hesap/saglik` ekleyip tarayıcıda aç.
Not: Ücretsiz planda sunucu 15 dakika kullanılmazsa uyur; ilk açılış ~1 dakika sürer.
Sunumdan birkaç dakika önce adresi bir kez açın. Ücretsiz planda veritabanı
dosyası sunucu yeniden başlayınca sıfırlanabilir (demo için yeterli).

**B. Uygulama (Netlify)**
1. `WEB_YAYINLA.bat`'a çift tıkla, Render adresini yapıştır.
2. Derleme bitince açılan Netlify sayfasına giriş yap, `build\web` klasörünü kutuya sürükle.
3. Netlify `https://....netlify.app` linkini verir; hocalara bu linki gönder.

**C. Google girişi için**
Google Cloud → Kimlik bilgileri → Web istemcisi → *Yetkili JavaScript kaynakları*
listesine Netlify linkini (ör. `https://abonelik-asistani.netlify.app`) ekle.
OAuth izin ekranında uygulamanın **Yayında (In production)** olduğundan emin ol.
