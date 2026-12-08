# Rig Buddy for iOS

[Rig Buddy Studio](https://github.com/okokbudak/rig-buddy-studio) (Orhan Kökbudak, GPL-3.0) için iPhone/iPad istemcisi.
Euro Truck Simulator 2 / American Truck Simulator için telefonu buton kutusuna ve yol bilgisayarına çevirir.

## Özellikler (v1.0)
- **Buton kutusu:** sayfalar, 103 oyun işlevi, ikonlar, renkler, dokun / basılı tut, buton boyutu (genişlik × yükseklik),
  hazır sayfalar (ışıklar, vites ve frenler, kameralar, kabin ve radyo, sürüş yardımı). Tuş boşsa oyunun `controls.sii`
  dosyasındaki tuşu kullanır.
- **Yol bilgisayarı:** hız, hız limiti, vites, devir, hız sabitleyici, yakıt, AdBlue, sıcaklıklar, basınçlar, hasarlar,
  iş bilgisi (yük, nereden/nereye, kalan yol, kazanç), ışıklar.
- **Sesli komut (v1.1):** iPhone'un Türkçe konuşma tanımasıyla "farları aç", "dörtlüleri yak", "el freni", "kruz artır",
  "kamera değiştir" gibi ~100 komut. Buton kutusundaki mikrofon düğmesiyle ya da **Ses** sekmesinden açılır.
- **Eşleştirme:** PC'deki 6 haneli kod bir kez girilir, sonra otomatik bağlanır.

Harita/navigasyon, iş ilanları, radyo ve ses modları bu sürümde yok.

## Kullanım
1. PC'de Rig Buddy Studio kurulu ve açık olsun.
2. Uygulamada **Bağlantı** sekmesine PC'nin IP adresini yaz, **Bağlan**.
3. "Yerel ağdaki cihazlar" iznine **İzin ver**.
4. PC'de görünen 6 haneli kodu gir, **Eşleştir**.

## IPA derleme
Her push'ta GitHub Actions (macOS) imzasız `RigBuddy-unsigned.ipa` üretir: **Actions → son çalıştırma → Artifacts → RigBuddy-ipa**.
IPA'yı GBox / Sideloadly / AltStore gibi bir araçla kendi sertifikanla imzalayıp kur.

## Lisans
GPL-3.0 (bkz. `LICENSE`). Buton işlev listesi (`actions.json`) ve ikonlar (`icons.json`) Rig Buddy Studio'dan alınmıştır.
SCS Software ile ilgisi yoktur; Euro Truck Simulator 2 ve American Truck Simulator SCS Software'in tescilli markalarıdır.
