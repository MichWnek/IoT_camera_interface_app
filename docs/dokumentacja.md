# Fotopułapka AI - dokumentacja techniczna

Energooszczędna fotopułapka do badań nad małymi ssakami (proof of concept). Czujnik ruchu PIR budzi urządzenie, model AI na module Grove Vision AI V2 sprawdza, czy w kadrze jest zwierzę, i tylko wtedy zapisuje serię zdjęć na kartę microSD. Urządzenie działa offline. Telefon łączy się z nim lokalnie przez Bluetooth (status, konfiguracja) i Wi-Fi (podgląd kadru).

**Zawartość repozytorium**

| Ścieżka | Zawartość |
|---|---|
| [`hardware/firmware/camera_trap_fw`](../hardware/firmware/camera_trap_fw) | firmware urządzenia (Arduino, XIAO ESP32-C3) |
| [`hardware/README.md`](../hardware/README.md) | podłączenie, kompilacja, protokół BLE, test |
| [`hardware/tools/ble_test.py`](../hardware/tools/ble_test.py) | tester BLE z komputera |
| [`lib/`](../lib), [`test/`](../test) | aplikacja mobilna (Flutter) i jej testy |
| [`docs/development_plan.md`](development_plan.md) | specyfikacja i architektura aplikacji |
| [`docs/app_integration.md`](app_integration.md) | integracja aplikacji z urządzeniem |

## 1. Architektura i przepływ danych

![Przepływ danych](przeplyw_uproszczony.png)

Niebieskie strzałki ciągłe oznaczają dane użytkowe, czerwone przerywane - sterowanie. Pełny diagram: [`przeplyw_danych_pelny.png`](przeplyw_danych_pelny.png).

## 2. Sprzęt

| Element | Rola | Koszt |
|---|---|---|
| Seeed XIAO ESP32-C3 + Grove Vision AI V2 (zestaw) | sterowanie, deep sleep, BLE, Wi-Fi; akcelerator AI | 91 zł |
| Kamera OV5647 z filtrem IR-CUT i diodami IR | obraz w dzień i w nocy | 138 zł |
| Czujnik ruchu PIR HC-SR501 | wybudzanie ESP32 | 5 zł (wypożyczony z uczelni) |
| Powerbank Huawei 13000 mAh | zasilanie 5 V przez USB | 100 zł |
| Karta microSD 32 GB (w module Grove) | zapis zdjęć | 30 zł |
| Filament do obudowy (druk 3D) | ochrona elektroniki | 25 zł |
| Uszczelki, inserty, przewody | uszczelnienie i montaż | 5 zł |
| **Razem** | | **394 zł** |

Ceny katalogowe części kupionych do prototypu. Czujnik PIR wypożyczyliśmy z uczelni, więc w tabeli podana jest jego cena katalogowa.

**Podłączenie:** XIAO wpięty w gniazdo modułu Grove (I2C), wyjście PIR do pinu D2 (GPIO4), zasilanie PIR z 5 V. Tylko piny GPIO0-5 mogą wybudzać ESP32-C3 z deep sleep, a D2 jest jedynym wolnym z nich. Szczegóły i ustawienia HC-SR501 (zworka H, czas na minimum): [`hardware/README.md`, sekcja 2](../hardware/README.md#2-podłączenie-xiao-esp32-c3).

**Obudowa:** projekt CAD i druk 3D z PLA. Ma osobne okna na kamerę i czujnik PIR, uszczelki oraz komorę na powerbank. Pliki CAD i STL nie są częścią repozytorium. PLA sprawdza się w prototypie, a do długotrwałej pracy w terenie warto użyć materiału bardziej odpornego na warunki atmosferyczne, np. ASA lub PETG.

## 3. Firmware

Cykl pracy ([`camera_trap_fw.ino`](../hardware/firmware/camera_trap_fw/camera_trap_fw.ino)):

1. **Sen** - ESP32 w deep sleep, wybudzenie przerwaniem z PIR ([`sleep_pir.cpp`](../hardware/firmware/camera_trap_fw/sleep_pir.cpp)).
2. **Detekcja** - Grove klasyfikuje `frames` klatek. Zdarzenie jest prawdziwe, gdy co najmniej `hits` klatek pokazuje zwierzę z pewnością ≥ `ai` ([`camera_grove.cpp`](../hardware/firmware/camera_trap_fw/camera_grove.cpp)).
3. **Zapis** - tylko gdy wykryto zwierzę. Grove zapisuje serię zdjęć JPEG na swoją kartę microSD przez `rec` s (domyślnie 10 s), dłużej, dopóki PIR wykrywa ruch (maks. 60 s) ([`trap_event.cpp`](../hardware/firmware/camera_trap_fw/trap_event.cpp)).
4. **Okno BLE** - przez `win` s można połączyć się telefonem, potem urządzenie wraca do snu. Co `adv` minut budzi się też samo, żeby rozgłaszać BLE.

Parametry i ich zakresy: [`config.h`](../hardware/firmware/camera_trap_fw/config.h). Konfiguracja zapisywana w pamięci NVS: [`device_state.cpp`](../hardware/firmware/camera_trap_fw/device_state.cpp). Serwer BLE (STATUS, CONFIG, COMMAND, RESPONSE): [`ble_service.cpp`](../hardware/firmware/camera_trap_fw/ble_service.cpp). Punkt dostępowy Wi-Fi i strumień MJPEG: [`wifi_stream.cpp`](../hardware/firmware/camera_trap_fw/wifi_stream.cpp). Opis protokołu: [`hardware/README.md`, sekcja 5](../hardware/README.md#5-protokół-ble).

**Odtworzenie** ([szczegóły](../hardware/README.md#4-kompilacja-arduino-ide-2x)):
1. Arduino IDE 2.x, pakiet płytek *esp32 by Espressif*, płytka **XIAO_ESP32C3**.
2. Tools → Partition Scheme → **Huge APP (3MB No OTA)** (BLE i Wi-Fi nie mieszczą się w domyślnej partycji).
3. Biblioteki: **ArduinoJson** v7 i **Seeed_Arduino_SSCMA** (v1.0.3+).
4. W `config.h` ustawić `USE_GROVE_VISION_AI 1` i listę klas „zwierzę” w `ANIMAL_CLASS_NAMES`.
5. Wgrać szkic `camera_trap_fw.ino`, a model na Grove przez SenseCraft AI (sekcja 4).
6. Test: Serial Monitor (115200) i `python hardware/tools/ble_test.py` (wymaga `pip install bleak`). Komenda `TRIGGER` symuluje PIR ([test w domu](../hardware/README.md#6-test-w-domu)).

## 4. Model AI

- **Dane:** ok. 3500 nagrań z badań terenowych z etykietami (zwierzę / brak, opcjonalnie gatunek) od doktorantki prowadzącej badania nad małymi ssakami. Nagrania przeanalizowano modelem SpeciesNet, a różnice z etykietami poprawiono ręcznie.
- **Wybór modelu:** porównano 10 modeli na komputerze (czas obliczeń, pamięć, zużycie energii), następnie małe modele na module Grove. Wybrano **YOLOv8n (wejście 192 px, kwantyzacja INT8)**, który na zbiorze testowym 296 nagrań dawał lepsze wyniki niż drugi testowany model.
- **Trening:** dotrenowanie YOLOv8n (Ultralytics) na klatkach z nagrań, z podziałem na zbiory uczący, walidacyjny i testowy oraz usunięciem bardzo podobnych klatek. Eksport do INT8 i wgranie na moduł przez platformę SenseCraft AI.
- **Analiza po zgraniu karty:** osobna aplikacja na komputer z modelem SpeciesNet (opis niżej) jako pomoc przy ręcznym przeglądzie.

Skrypty treningowe i wagi modelu nie są częścią repozytorium.

### Aplikacja do rozpoznawania zwierząt

Aplikacja okienkowa w Pythonie (Tkinter) do analizy filmów z fotopułapek modelem Google SpeciesNet z filtrem geograficznym dla Polski (`POL`). Kod i pełna instrukcja: [`m-c-j/animal_recognition`](https://github.com/m-c-j/animal_recognition).

Działanie ([`speciesnet_video_app.py`](https://github.com/m-c-j/animal_recognition/blob/main/speciesnet_video_app.py)):

1. Użytkownik wybiera folder z filmami (`.mp4`, `.avi`, `.mov`, `.mkv`, `.wmv`, `.m4v`) i miejsce zapisu pliku Excel `.xlsx`. Inne pliki w folderze są pomijane.
2. Z każdego filmu co zadany odstęp czasu wycinane są klatki (OpenCV), które ocenia SpeciesNet.
3. Wyniki poniżej progu pewności oraz etykiety puste, „human” i „vehicle” są odrzucane.
4. Każdy film dostaje w kolumnie `present` jedną z trzech wartości: `tak` (małe zwierzę: *vole*, *mouse*, *rodent*, *squirrel*), `inne` (inne zwierzę) albo `nie`. Excel zawiera też gatunek (`species`), najwyższą pewność (`confidence`) i listę wszystkich wykrytych gatunków (`all_detected`).

Działanie można dostosować dwoma parametrami. Krótszy odstęp między klatkami zmniejsza ryzyko pominięcia zwierzęcia, ale znacznie wydłuża analizę. Wyższy próg pewności sprawia, że klasyfikator jest bardziej surowy. Zalecany odstęp to 0,5 s, a próg pewności 0,75 dla nagrań dziennych i 0,40 dla nocnych. Niższy próg wiąże się z większym ryzykiem fałszywych alarmów.

Aplikacja przyjmuje pliki wideo i w projekcie służyła do analizy nagrań z badań terenowych. Fotopułapka zapisuje serie zdjęć JPEG, więc przed analizą jej materiału trzeba złożyć zdjęcia w film albo dodać do aplikacji obsługę folderów ze zdjęciami.

**Odtworzenie** ([instrukcja](https://github.com/m-c-j/animal_recognition#readme)): Python 3.10-3.12, `pip install -r requirements.txt`, a potem `python speciesnet_video_app.py`. Na Windows i macOS wystarczą pliki `uruchom_windows.bat` i `uruchom_mac.command`, które same tworzą środowisko. Przy pierwszym uruchomieniu pobierane są biblioteki i wagi modelu (ok. 300 MB), potem aplikacja działa offline.

![Aplikacja do rozpoznawania zwierząt w trakcie analizy](screenshot_recognition_app.png)

*Analiza folderu z 207 nagraniami: dziennik z wynikiem dla każdego filmu i liczniki wyników (tak / inne / nie).*

## 5. Aplikacja mobilna

Flutter (Android), zarządzanie stanem Bloc/Cubit ([`lib/state`](../lib/state)). Główne biblioteki: `flutter_blue_plus` (BLE), `sqflite` (baza danych), `geolocator` i `flutter_compass` (nawigacja), `permission_handler`.

| Funkcja | Kod |
|---|---|
| lista kamer, lokalna baza SQLite | [`lib/data/database`](../lib/data/database) |
| wyszukiwanie urządzeń z RSSI, połączenie | [`nearby_devices_screen.dart`](../lib/features/nearby/view/nearby_devices_screen.dart), [`flutter_blue_plus_adapter.dart`](../lib/data/ble/flutter_blue_plus_adapter.dart) |
| status, konfiguracja, komendy BLE | [`ble_camera_service.dart`](../lib/data/camera/ble_camera_service.dart), [`camera_protocol.dart`](../lib/data/camera/camera_protocol.dart), [`configuration_screen.dart`](../lib/features/configuration/view/configuration_screen.dart) |
| podgląd kadru na żywo (MJPEG przez Wi-Fi) | [`lib/features/live_view`](../lib/features/live_view), [`mjpeg_decoder.dart`](../lib/data/stream/mjpeg_decoder.dart) |
| nawigacja: GPS, kompas, tryb ciepło-zimno (RSSI) | [`lib/features/navigation`](../lib/features/navigation), [`lib/data/location`](../lib/data/location) |
| motyw nocny (tylko czerwienie) | [`app_theme.dart`](../lib/core/theme/app_theme.dart) |

**Odtworzenie:** zainstalować Flutter SDK, w katalogu repozytorium uruchomić `flutter pub get`, a potem `flutter run` na telefonie z Androidem (wymagane uprawnienia Bluetooth i lokalizacji). Testy: `flutter test`. Tryb testowy bez sprzętu: `flutter run --dart-define=FAKE_CAMERAS=true` ([`main.dart`](../lib/main.dart)).

**Instalacja bez Fluttera:** gotowy plik APK jest w zakładce [Releases](https://github.com/MichWnek/IoT_camera_interface_app/releases) repozytorium (wydanie `v0.1.0`). Wystarczy pobrać go na telefon z Androidem i zezwolić na instalację z nieznanych źródeł ([szczegóły](../README.md#instalacja-bez-fluttera-plik-apk)).

**Zrzuty ekranu** (tryb testowy z symulowanymi kamerami, więc stan baterii i lokalizacje są przykładowe):

<table>
<tr>
<td align="center" width="33%"><img src="screenshot_dashboard.png" width="230" alt="Lista kamer"><br><sub><b>Lista kamer</b> - stan baterii i karty SD, liczba nagrań, zapisana lokalizacja, połączenie i usypianie kamery.</sub></td>
<td align="center" width="33%"><img src="screenshot_camera_config2.png" width="230" alt="Ekran kamery"><br><sub><b>Ekran kamery</b> - status, aktualizacja lokalizacji, podgląd na żywo przez Wi-Fi i konfiguracja.</sub></td>
<td align="center" width="33%"><img src="screenshot_camera_config.png" width="230" alt="Konfiguracja detekcji"><br><sub><b>Konfiguracja</b> - parametry detekcji i wybudzania wysyłane do urządzenia (tabela niżej) oraz komendy testowe.</sub></td>
</tr>
<tr>
<td align="center"><img src="screenshot_navigation.png" width="230" alt="Nawigacja do kamery"><br><sub><b>Nawigacja</b> - kompas, odległość i kierunek do zapisanej lokalizacji kamery.</sub></td>
<td align="center"><img src="screenshot_dashboard_dark.png" width="230" alt="Motyw nocny"><br><sub><b>Motyw nocny</b> - same odcienie czerwieni, żeby nie oślepiać w terenie po zmroku.</sub></td>
<td></td>
</tr>
</table>

| Ustawienie w aplikacji | Parametr firmware | Znaczenie |
|---|---|---|
| AI Threshold | `ai` | minimalna pewność, żeby klatka liczyła się jako zwierzę |
| Frames to check | `frames` | liczba klatek ocenianych po wybudzeniu przez PIR |
| Animal frames needed | `hits` | ile z nich musi pokazać zwierzę, żeby rozpocząć zapis |
| Recording length | `rec` | długość zapisu, wydłużana, dopóki PIR wykrywa ruch |
| Ignore motion after an event | `cool` | czas po zdarzeniu, w którym ruch nie budzi kamery |
| Wake up for the app | `adv` | co ile minut kamera budzi się, żeby można było się z nią połączyć |
| Stay connectable for | `win` | jak długo po wybudzeniu przyjmuje połączenie |

## 6. Rozwiązania rozważane, ale nieużyte

| Rozwiązanie | Dlaczego odrzucone |
|---|---|
| Wysyłka nagrań przez LTE i analiza w chmurze | brak zasięgu w lesie, duży koszt energetyczny transmisji |
| Kamera stale porównująca klatki (analiza różnicowa) zamiast PIR | ciągłe wybudzanie kamery wyczerpuje baterię |
| Rockchip RV1103 z kamerą SC3336 | Linux, długi start (1-2 s) |
| Sam ESP32 bez akceleratora AI | zbyt wolna inferencja przy małej pamięci RAM |
| Czujniki odbiciowe zamiast PIR | duży pobór w spoczynku, reagują na roślinność |
| Przemysłowe PIR Panasonic EKMB | wysoka cena i trudna dostępność w Polsce |
| MegaDetector i SpeciesNet jako filtr | niezadowalające wyniki w testach doktorantki; SpeciesNet pozostał tylko do analizy po zgraniu karty |
| Klasyfikatory MobileNet i FOMO | rozważane jako lekkie modele; w testach wybrano YOLOv8n |
| Nagrywanie od razu i usuwanie pustych nagrań po fakcie | prostsze i oszczędniejsze jest zapisywanie dopiero po detekcji |
| Zapis zdjęć przez ESP32 na osobną kartę SD (tryb `ESP_SD`) | wolniejszy (1-5 kl./s) niż zapis bezpośrednio przez Grove; tryb pozostał w kodzie |
| Sterowanie diodami IR przez MOSFET z ESP32 | odłożone; w PoC diody są zasilane z modułu kamery |

## 7. Ograniczenia prototypu

- Powerbank może się wyłączyć przy bardzo małym poborze w czasie snu i nie podaje poziomu naładowania ([szczegóły](../hardware/README.md#3-zasilanie-z-powerbanku--przeczytaj-przed-testem-w-terenie)). Docelowo dwa ogniwa Li-ion ze stabilizatorem.
- Moduł Grove i diody IR są zasilane cały czas. Docelowo potrzebny jest przełącznik zasilania (MOSFET).
- Klasyfikacja trwa 0,1-0,3 s na klatkę, więc bardzo szybkie zwierzę może zdążyć wyjść z kadru.

## 8. Wkład członków zespołu

**Stanisław Ptaszyński** - Utworzenie arkusza zadań i wspólnego katalogu dokumentacji. Spisanie 3 koncepcji systemu w j. angielskim, zatwierdzenie u prowadzącego i przekazanie doktorantce. Komunikacja z prowadzącym i doktorantkami: przedstawianie decyzji projektowych, raporty z postępów, pozyskanie ok. 3500 nagrań z badań wraz z etykietami. Odbiór czujnika PIR z instytutu oraz odbiór i zwrot dysku z nagraniami. Organizacja i prowadzenie spotkań zespołu, cotygodniowe podsumowania prac. Prowadzenie karty przebiegu projektu, diagram przepływu danych w systemie IoT, prezentacja projektu, scenariusz pokazu działania fotopułapki oraz dokumentacja zbiorcza projektu. Przekazanie doktorantkom informacji o ukończonej fotopułapce.

**Paweł Barnaś** - Przegląd istniejących rozwiązań konstrukcyjnych fotopułapek. Konsultacje wymiarowe z zespołem sprzętowym, szkic i projekt CAD obudowy. Przygotowanie modelu w slicerze i wydruk dwóch prototypów z PLA. Uszczelnienie obudowy i dopasowanie okna czujnika PIR. Modyfikacja projektu pod powerbank i wydruk finalnej obudowy. Montaż komponentów elektronicznych w obudowie i testy szczelności. Wsparcie prac nad aplikacją.

**Igor Walasek** - Porównanie czujników ruchu PIR pod kątem zużycia energii, zasięgu i skuteczności wykrywania małych zwierząt, rekomendacja wyboru. Uruchomienie czujnika HC-SR501 i opracowanie metodyki testów. Testy czujnika na ludziach, psie oraz zwierzętach (gołąb, jeż, chomik, dudek). Testy komunikacji Bluetooth na ESP32. Wgranie dotrenowanego modelu YOLO na moduł Grove Vision AI V2. Testy działania całego układu po wprowadzanych zmianach.

**Kacper Gałczyk** - Przegląd platform sprzętowych (ESP32-S3/C3, Rockchip RV1103) i kamer (OV2640, OV5640, SC3336) pod kątem energii i obsługi AI. Wybór i zakup zestawu XIAO ESP32-C3 + Grove Vision AI V2 jako akceleratora AI, uruchomienie modułu z kamerą, wymiana kamery na OV5647 z filtrem IR-CUT. Koncepcja zasilania (powerbank w prototypie, docelowo dwa ogniwa Li-ion ze stabilizatorem) i dobór karty microSD. Napisanie firmware ([`hardware/`](../hardware)): głębokie uśpienie z wybudzaniem przez PIR, klasyfikacja klatek na Grove i decyzja o nagraniu, zapis na kartę SD, serwer Bluetooth (status, konfiguracja, komendy), punkt dostępowy Wi-Fi z podglądem wideo MJPEG, zapis konfiguracji w pamięci urządzenia. Skrypt testowy BLE, dokumentacja protokołu dla aplikacji i schemat elektroniczny systemu.

**Maciej Kochan** - Analiza koncepcji systemu i sposobów ograniczenia zużycia energii przez model (architektura FOMO, kwantyzacja INT8, analiza wycinka obrazu). Przegląd dostępnych zbiorów danych. Przeniesienie nagrań od doktorantki na Google Drive i wyszukanie dodatkowych nagrań gryzoni. Analiza ok. 1700 nagrań modelem SpeciesNet, porównanie z etykietami doktorantki i ręczna korekta różnic. Lokalna baza danych SQLite w aplikacji mobilnej wraz z testami ([`lib/data/database`](../lib/data/database)). Aplikacja na komputer z modelem SpeciesNet do klasyfikacji gatunków na zgranych nagraniach ([`animal_recognition`](https://github.com/m-c-j/animal_recognition)).

**Miłosz Gibała** - Propozycja podziału modeli (lekki klasyfikator INT8 na urządzeniu, MegaDetector + SpeciesNet poza nim). Uruchomienie 10 modeli na komputerze z pomiarem czasu obliczeń, zajętości pamięci i zużycia energii. Uruchomienie modeli na module Grove Vision AI V2. Analiza ok. 1800 nagrań modelem SpeciesNet i porównanie z etykietami doktorantki. Testy modeli na nowej kamerze. Porównanie dwóch małych modeli na zbiorze testowym 296 nagrań i wybór YOLOv8n (192 px, INT8). Dotrenowanie YOLOv8n na większym zbiorze z podziałem na zbiory uczący, walidacyjny i testowy oraz usunięciem bardzo podobnych klatek. Wdrożenie SpeciesNet do aplikacji.

**Michał Wnęk** - Zdefiniowanie person użytkowników i scenariuszy interakcji, porównanie wariantów projektu pod kątem potrzeb użytkownika. Specyfikacja aplikacji mobilnej: funkcje, architektura, plan implementacji, diagramy interakcji ([`development_plan.md`](development_plan.md)). Implementacja aplikacji we Flutterze ([`lib/`](../lib)): struktura projektu, motyw jasny i nocny, modele danych, zarządzanie stanem i nawigacja. Integracja z urządzeniem przez Bluetooth oraz podgląd kadru na żywo przez Wi-Fi. Nawigacja do kamery w terenie: zapis lokalizacji GPS, kompas oraz tryb ciepło-zimno po sile sygnału BLE. Integracja z lokalną bazą danych.

## 9. Źródła

**Sprzęt i firmware**
- Grove Vision AI Module V2 - dokumentacja Seeed Studio: https://wiki.seeedstudio.com/grove_vision_ai_v2/
- Wdrażanie modelu na Grove Vision AI V2 przez SenseCraft AI: https://wiki.seeedstudio.com/grove_vision_ai_v2_workspace
- Biblioteka Seeed_Arduino_SSCMA: https://github.com/Seeed-Studio/Seeed_Arduino_SSCMA
- Pakiet płytek ESP32 dla Arduino (arduino-esp32): https://github.com/espressif/arduino-esp32
- ArduinoJson: https://arduinojson.org
- Bleak (BLE w Pythonie, tester): https://github.com/hbldh/bleak

**Modele AI**
- Ultralytics YOLOv8: https://github.com/ultralytics/ultralytics
- SpeciesNet: https://github.com/google/cameratrapai
- MegaDetector: https://github.com/agentmorris/MegaDetector

**Aplikacja do analizy nagrań**
- OpenCV (`opencv-python`): https://opencv.org
- pandas: https://pandas.pydata.org
- openpyxl: https://openpyxl.readthedocs.io

**Aplikacja mobilna**
- Flutter: https://flutter.dev
- flutter_blue_plus: https://pub.dev/packages/flutter_blue_plus
- flutter_bloc: https://pub.dev/packages/flutter_bloc
- sqflite: https://pub.dev/packages/sqflite
- geolocator: https://pub.dev/packages/geolocator
- flutter_compass: https://pub.dev/packages/flutter_compass

## 10. Prototyp

![Prototyp fotopułapki](fotopulapka_zdjecie.jpg)
