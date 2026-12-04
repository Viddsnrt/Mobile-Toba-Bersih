# Aturan ProGuard/R8 untuk build release Toba Bersih.
# Flutter sudah menambahkan aturan bawaannya sendiri; file ini untuk aturan tambahan.
# File ini WAJIB ada: Android Gradle Plugin versi baru menggagalkan build release
# bila file yang dirujuk Flutter tidak ditemukan.

# Firebase Messaging (notifikasi push)
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**
