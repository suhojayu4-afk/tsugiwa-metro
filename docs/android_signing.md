# Android release signing

A release build (`flutter build appbundle` / `flutter build apk --release`) is
signed with the upload key named in `android/key.properties`. Without that file
the release build stops with an error — it never falls back to the debug key.

Neither the keystore nor `key.properties` is in git (`android/.gitignore`).
Keep a copy of both somewhere safe: losing the keystore means asking Google
Play to reset the upload key.

## 1. Make the keystore (once)

```powershell
& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkeypair -v -keystore C:\dev\tsugiwa-metro\android\upload-keystore.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

It asks for a password (twice) and a few name questions.

## 2. Write `android/key.properties`

```properties
storeFile=upload-keystore.jks
storePassword=<the password from step 1>
keyAlias=upload
keyPassword=<the same password>
```

`storeFile` is relative to the `android/` folder.

## 3. Build

```powershell
C:/dev/flutter/bin/flutter.bat build appbundle --release --obfuscate --split-debug-info=build/symbols --dart-define-from-file=secrets.json
```
