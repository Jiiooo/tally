# google_mlkit_text_recognition merujuk pengenal aksara lain yang pustakanya tidak
# disertakan. App ini hanya memakai TextRecognitionScript.latin.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# Aturan bawaan firebase-components hanya menyimpan class registrar, bukan konstruktornya,
# sehingga R8 full mode membuangnya dan OCR gagal (NoSuchMethodException <init>).
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
