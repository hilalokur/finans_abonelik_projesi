"""Kullanıcı hesabı, abonelik ve anket verilerinin SQL Server'da tutulması."""
from .ortam import env_yukle

# Veritabanı bağlantı cümlesi ve SMTP ayarları modüller yüklenmeden okunmalı.
env_yukle()
