/// Google ile giriş için OAuth "Web uygulaması" istemci kimliği (Client ID).
///
/// Google Cloud Console → API'ler ve Hizmetler → Kimlik bilgileri →
/// "OAuth istemci kimliği oluştur" → Web uygulaması. Çıkan kimliği aşağıya
/// yapıştır (…apps.googleusercontent.com ile biter) veya çalıştırırken ver:
///   flutter run --dart-define=GOOGLE_CLIENT_ID=xxxx.apps.googleusercontent.com
/// Ayrıntılı adımlar: KURULUM.md → "Google ile giriş".
const String googleWebClientId = String.fromEnvironment(
  'GOOGLE_CLIENT_ID',
  defaultValue: '1064476990785-vacps3j1ttgpn6qf6mv76uetbru8m570.apps.googleusercontent.com',
);
