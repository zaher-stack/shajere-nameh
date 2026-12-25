# Keep Firebase registrars so R8 does not emit noisy missing-class warnings in logcat.
-keep class com.google.firebase.installations.FirebaseInstallationsKtxRegistrar { *; }
-keep class com.google.firebase.messaging.FirebaseMessagingKtxRegistrar { *; }
-dontwarn com.google.firebase.installations.FirebaseInstallationsKtxRegistrar
-dontwarn com.google.firebase.messaging.FirebaseMessagingKtxRegistrar
