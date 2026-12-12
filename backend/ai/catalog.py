"""Bilinen abonelik hizmetleri ve sık görülen tek seferlik harcama yerleri.

Fiyatlar SENTETİK veri üretimi içindir; gerçek tarifeleri yansıtmaz.
`aliases`: ekstrede görülebilecek yazımlar (OCR sözlük düzeltmesi ve
satıcı normalizasyonu için kullanılır).
"""

SUBSCRIPTIONS = [
    # ad, kategori, para birimi, aylık temel fiyat, periyot(gün), ekstre yazımları
    {"name": "Netflix", "category": "Video", "currency": "TRY", "price": 229.99, "period": 30,
     "aliases": ["NETFLIX.COM", "NETFLIX ISTANBUL", "NETFLIX"]},
    {"name": "Spotify", "category": "Müzik", "currency": "TRY", "price": 99.99, "period": 30,
     "aliases": ["SPOTIFY", "SPOTIFY AB", "SPOTIFY P1A2B3"]},
    {"name": "YouTube Premium", "category": "Video", "currency": "TRY", "price": 79.99, "period": 30,
     "aliases": ["GOOGLE YOUTUBE", "YOUTUBE PREMIUM", "GOOGLE *YOUTUBEPREMIUM"]},
    {"name": "iCloud", "category": "Bulut", "currency": "TRY", "price": 39.99, "period": 30,
     "aliases": ["APPLE.COM/BILL", "APPLE ICLOUD", "ICLOUD STORAGE"]},
    {"name": "Google One", "category": "Bulut", "currency": "TRY", "price": 44.99, "period": 30,
     "aliases": ["GOOGLE ONE", "GOOGLE *GOOGLE ONE"]},
    {"name": "ChatGPT Plus", "category": "Yapay Zeka", "currency": "USD", "price": 20.00, "period": 30,
     "aliases": ["OPENAI *CHATGPT SUBSCR", "CHATGPT SUBSCRIPTION", "OPENAI"]},
    {"name": "Disney+", "category": "Video", "currency": "TRY", "price": 349.90, "period": 30,
     "aliases": ["DISNEY PLUS", "DISNEYPLUS"]},
    {"name": "Amazon Prime", "category": "Alışveriş", "currency": "TRY", "price": 69.90, "period": 30,
     "aliases": ["AMAZON PRIME TR", "AMZN PRIME"]},
    {"name": "HBO Max", "category": "Video", "currency": "TRY", "price": 249.90, "period": 30,
     "aliases": ["HBO MAX", "HBOMAX", "HBO MAX TR", "MAX.COM", "BLUTV", "BLU TV"]},
    {"name": "Exxen", "category": "Video", "currency": "TRY", "price": 159.90, "period": 30,
     "aliases": ["EXXEN", "EXXEN DIJITAL"]},
    {"name": "Adobe Creative Cloud", "category": "Yazılım", "currency": "USD", "price": 22.99, "period": 30,
     "aliases": ["ADOBE *CREATIVE CLOUD", "ADOBE SYSTEMS"]},
    {"name": "Microsoft 365", "category": "Yazılım", "currency": "EUR", "price": 10.00, "period": 30,
     "aliases": ["MICROSOFT*365", "MSFT 365 PERSONAL"]},
    {"name": "Spor Salonu", "category": "Spor", "currency": "TRY", "price": 1500.00, "period": 30,
     "aliases": ["FITLIFE SPOR MERKEZI", "FITLIFE GYM"]},
    {"name": "Medium", "category": "Okuma", "currency": "USD", "price": 5.00, "period": 30,
     "aliases": ["MEDIUM.COM", "MEDIUM MONTHLY"]},
]

ONE_OFF_MERCHANTS = [
    "MIGROS", "A101", "BIM BIRLESIK MAGAZALAR", "SOK MARKETLER", "TRENDYOL", "HEPSIBURADA",
    "GETIR", "YEMEKSEPETI", "SHELL", "OPET", "STARBUCKS", "KAHVE DUNYASI", "IKEA", "DECATHLON",
    "MEDIAMARKT", "LC WAIKIKI", "BOYNER", "ISTANBULKART DOLUM", "ECZANE", "D&R", "MARTI",
    "BITAKSI", "SINEMA PINK", "BURGER KING",
]

def alias_table():
    """Ekstre yazımı -> kanonik abonelik adı sözlüğü."""
    t = {}
    for s in SUBSCRIPTIONS:
        t[s["name"].upper()] = s["name"]
        for a in s["aliases"]:
            t[a.upper()] = s["name"]
    return t

def by_name(name):
    for s in SUBSCRIPTIONS:
        if s["name"] == name:
            return s
    return None
