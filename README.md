# Call Bubble Recorder (Flutter + Native Android)

WhatsApp, WhatsApp Business, IMO, Telegram, Messenger এবং রেগুলার সিম কলে ইনকামিং বা আউটগোয়িং কল আসলেই স্ক্রিনে ভাসমান রেকর্ডিং আইকন (Floating Bubble) দেখায় এবং ক্লিক করলেই অডিও রেকর্ড করে সেভ করে। পাশাপাশি GitHub Releases থেকে সরাসরি অ্যাপের ভেতরেই অটোমেটিক আপডেট (In-App Auto-Update) সাপোর্ট করে।

## কীভাবে GitHub-এ পুশ করে অটো APK রিলিজ পাবেন

1. GitHub-এ একটি নতুন **Public** রিপোজিটরি তৈরি করুন (যেমন: `call-bubble-recorder`)।
   *(পাবলিক রিপোজিটরি হলে অ্যাপের ইন-অ্যাপ অটো-আপডেট কোনো টোকেন ছাড়াই কাজ করবে।)*
2. এই ZIP ফাইলটি আনজিপ করে ফোল্ডারের ভেতরে টার্মিনাল/PowerShell ওপেন করে নিচের কমান্ডগুলো চালান:

```bash
git init
git add .
git commit -m "Initial release: Call Bubble Recorder"
git branch -M main
git remote add origin https://github.com/YOUR_USERNAME/call-bubble-recorder.git
git push -u origin main
```

3. পুশ করার ৩–৪ মিনিটের মধ্যে GitHub রিপোজিটরির **Releases** ট্যাবে `CallBubbleRecorder-v1.0.1.apk` তৈরি হয়ে যাবে।

## অ্যাপের ভেতর থেকে ঝামেলামুক্ত অটো-আপডেটের জন্য স্থায়ী Keystore (.jks) সেটআপ

প্রথমবার কোনো Secret ছাড়াই APK বিল্ড হয়ে যাবে। তবে ভবিষ্যতে **পুরোনো অ্যাপ আনইনস্টল না করেই** সরাসরি অ্যাপের ভেতর থেকে নতুন ভার্সন আপডেট করার জন্য একবার স্থায়ী Keystore সেট করে নিন:

1. আপনার কম্পিউটারে PowerShell/CMD-এ নিচের কমান্ড চালিয়ে `.jks` ফাইল বানান:
```bash
keytool -genkey -v -keystore callbubble-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias callbubble
```
2. `.jks` ফাইলটিকে Base64 টেক্সটে রূপান্তর করুন (PowerShell):
```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("callbubble-release.jks")) | Set-Clipboard
```
3. GitHub রিপোজিটরিতে যান: **Settings -> Secrets and variables -> Actions -> New repository secret** এবং এই ৪টি Secret যোগ করুন:
   - `KEYSTORE_BASE64` = ক্লিপবোর্ডে কপি করা Base64 টেক্সট
   - `KEYSTORE_PASSWORD` = আপনার keystore পাসওয়ার্ড
   - `KEY_ALIAS` = `callbubble`
   - `KEY_PASSWORD` = আপনার key পাসওয়ার্ড

এরপর থেকে যতবার কোড পুশ করবেন, অটোমেটিক নতুন ভার্সন (`v1.0.2`, `v1.0.3`...) রিলিজ হবে এবং মোবাইলে অ্যাপটি ওপেন করলেই **নতুন আপডেট ডাউনলোড ও ইনস্টল** করার পপ-আপ চলে আসবে!
