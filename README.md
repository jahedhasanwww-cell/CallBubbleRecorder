# Device Care — App Lock (Fingerprint/PIN) & Permanent Storage

- **অ্যাপ লক (ফিঙ্গারপ্রিন্ট / ফোনের লক / ৪-ডিজিট পিন):** সেটিংস থেকে চালু করলে আপনার ফিঙ্গারপ্রিন্ট, ফোনের লক বা ৪ সংখ্যার পিন ছাড়া কেউ অ্যাপে ঢুকতে পারবে না।
- **আনইনস্টল ও ডাটা ক্লিয়ারেও রেকর্ডিং থাকবে:** স্ট্যাটাস ট্যাব থেকে "১. স্থায়ী স্টোরেজ (All Files Access)" চালু করলে প্রতিটি রেকর্ডিং সরাসরি `Internal Storage / Device Care` ফোল্ডারে `.nomedia` সহ সেভ হবে—অ্যাপ আনইনস্টল বা Clear Data করলেও কোনো রেকর্ডিং ডিলিট হবে না এবং মিউজিক প্লেয়ারেও বাজবে না।

## GitHub-এ পুশ করে আপডেট নেওয়ার কমান্ড

```bash
git add .
git commit -m "Add Fingerprint/PIN app lock and permanent Device Care storage"
git push origin main
```
