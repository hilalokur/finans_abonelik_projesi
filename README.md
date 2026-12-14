<p align="center">
  <img src="assets/icons/app_logo.png" width="120" alt="Akıllı Abonelik ve Finans Asistanı logosu">
</p>

<h1 align="center">Akıllı Abonelik ve Finans Asistanı</h1>

<p align="center"><i>Tüm aboneliklerin ve düzenli giderlerin tek bir yerde.</i></p>

Akıllı Abonelik ve Finans Asistanı; dijital aboneliklerini ve düzenli giderlerini tek bir yerde
takip etmeni, banka ekstrelerinden abonelikleri otomatik bulmanı ve gereksiz harcamaları fark
etmeni sağlayan bir **Flutter** uygulaması ve **FastAPI** sunucusudur. Bitirme projesi olarak
geliştirilmiştir.

## Özellikler

**Hesap ve güvenlik**
- E-posta + şifre ile kayıt ve giriş, **Google ile giriş**, misafir modu
- Kayıtta e-postaya gönderilen **6 haneli doğrulama kodu** (5 dakika geçerli, 5 deneme hakkı)
- Şifre sıfırlama ve **e-posta adresi değiştirme** (yeni adrese kod gider, tüm veriler hesapta kalır)
- Şifreler sunucuda PBKDF2 ile özetlenerek saklanır

**Abonelik takibi**
- Abonelik ekleme, düzenleme ve detay görüntüleme
- Aylık / yıllık gider özeti, kategori bazlı harcama analizi
- **Zam ve indirim takibi:** abonelik kartında "Zam: eski → yeni (+%x)", analizde fiyatı artan abonelikler
- Ödeme takvimi ve ödeme hatırlatma bildirimleri
- CSV ve PDF rapor dışa aktarma

**Belge ve ekstre analizi**
- Fatura / fiş fotoğrafından **OCR** ile abonelik formu doldurma (kamera veya galeri)
- **Banka ekstresi analizi:** PDF (metinli veya taranmış), CSV, JPG ve PNG; birden çok dosya aynı anda
- Yabancı para birimli işlemler (USD, EUR, GBP), örneğin iCloud ve Apple ödemeleri
- **Yinelenen ödeme tespiti:** kural tabanlı kontrol + Rastgele Orman (Random Forest) sınıflandırıcı
- Gelecek ayların gider tahmini

**Döviz**
- Kurlar **TCMB**'den alınır (döviz satış). Uygulama açıkken 30 dakikada bir yenilenir.
- TCMB'ye ulaşılamazsa Avrupa Merkez Bankası kuru kullanılır; sabit ya da uydurma kur kullanılmaz.

**Asistan ve anket**
- **Finans asistanı:** harcama, yaklaşan ödeme ve iptal önerisi sorularını kullanıcının kendi verilerinden yanıtlar
- **Aylık kullanım anketi:** kullanım sıklığına göre iptal / daha ucuz paket / yıllık plan önerisi

**Arayüz**
- Türkçe / İngilizce dil desteği
- Android, iOS ve web

## Kullanılan teknolojiler

| Katman | Teknoloji |
|---|---|
| Mobil / web uygulaması | Flutter (Dart) |
| Sunucu | Python, FastAPI |
| Veritabanı | SQL Server (yoksa otomatik olarak SQLite) |
| OCR ve belge okuma | Tesseract (pytesseract), pdfplumber |
| Makine öğrenmesi | scikit-learn (Rastgele Orman) |
| Döviz kuru | TCMB gösterge kurları, yedek olarak Avrupa Merkez Bankası |


**2. Uygulama**

```bash
flutter pub get
flutter run              # emülatör veya telefon
flutter run -d chrome    # web
```

Emülatör sunucuya `10.0.2.2:8000`, web `localhost:8000` üzerinden bağlanır.


## Ekip

- Serra ÇOLAK
- Hilal Nur OKUR
- Ezgi Yaren YAZICI
