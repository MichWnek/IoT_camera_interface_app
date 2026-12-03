# Fotopułapka AI - dokumentacja (wersja skrócona)

Energooszczędna fotopułapka do badań nad małymi ssakami (proof of concept). Czujnik ruchu budzi urządzenie, model AI na urządzeniu sprawdza, czy w kadrze jest zwierzę, i tylko wtedy zapisuje zdjęcia. Urządzenie działa offline, a telefon łączy się z nim lokalnie przez Bluetooth i Wi-Fi.

> Pełna dokumentacja techniczna - instrukcja odtworzenia projektu, uzasadnienie odrzuconych rozwiązań, pełny opis wkładu osób i źródła: [`dokumentacja.md`](dokumentacja.md).

| Część | Kod |
|---|---|
| Firmware urządzenia (Arduino, ESP32-C3) | [`hardware/firmware/camera_trap_fw`](../hardware/firmware/camera_trap_fw) - opis i instrukcja: [`hardware/README.md`](../hardware/README.md) |
| Aplikacja mobilna (Flutter) | [`lib/`](../lib) - plan i architektura: [`development_plan.md`](development_plan.md) |
| Protokół urządzenie ↔ aplikacja | [`app_integration.md`](app_integration.md) |

## 1. Przepływ danych

![Przepływ danych](przeplyw_uproszczony.png)

Niebieskie strzałki ciągłe oznaczają dane użytkowe, czerwone przerywane - sterowanie. Pełny diagram ze wszystkimi przepływami: [`przeplyw_danych_pelny.png`](przeplyw_danych_pelny.png).

## 2. Urządzenie

| Element | Rola |
|---|---|
| XIAO ESP32-C3 | sterowanie, głęboki sen, Bluetooth, Wi-Fi |
| Grove Vision AI V2 + kamera OV5647 (IR-CUT, diody IR) | obraz w dzień i w nocy, uruchamianie modelu, zapis zdjęć na kartę microSD |
| Czujnik ruchu PIR HC-SR501 | wybudzanie ESP32 |
| Powerbank 13000 mAh | zasilanie |
| Obudowa z druku 3D | uszczelniona, z oknem na czujnik PIR i miejscem na powerbank |

Koszt części prototypu: 394 zł ([zestawienie](dokumentacja.md#2-sprzęt)).

**Dlaczego tak:** PIR zużywa ułamek energii kamery, więc ESP32 może spać aż do wykrycia ruchu. Moduł Grove ma własny akcelerator AI, dzięki czemu model działa szybko i oszczędnie, czego sam ESP32 by nie zapewnił. Podłączenie: [tabela pinów](../hardware/README.md#2-podłączenie-xiao-esp32-c3).

## 3. Cykl pracy

1. **Sen** - ESP32 w deep sleep, pobór rzędu µA ([`sleep_pir.cpp`](../hardware/firmware/camera_trap_fw/sleep_pir.cpp)).
2. **Wybudzenie** - PIR wykrywa ruch i budzi ESP32.
3. **Detekcja** - model sprawdza kilka klatek. Zwierzę musi pojawić się w ustawionej liczbie klatek z pewnością powyżej progu ([`camera_grove.cpp`](../hardware/firmware/camera_trap_fw/camera_grove.cpp)).
4. **Zapis** - tylko gdy wykryto zwierzę. Zapis trwa ustawiony czas i wydłuża się, dopóki PIR wykrywa ruch. Bez zwierzęcia nic nie jest zapisywane ([`trap_event.cpp`](../hardware/firmware/camera_trap_fw/trap_event.cpp)).
5. **Powrót do snu** - po krótkim oknie na połączenie z telefonem.

Co kilka minut urządzenie budzi się na kilka sekund i rozgłasza sygnał Bluetooth, żeby telefon mógł się połączyć. Wszystkie czasy i progi są ustawiane z aplikacji ([`config.h`](../hardware/firmware/camera_trap_fw/config.h), [`device_state.cpp`](../hardware/firmware/camera_trap_fw/device_state.cpp)). Logika całego cyklu: [`camera_trap_fw.ino`](../hardware/firmware/camera_trap_fw/camera_trap_fw.ino).

## 4. Komunikacja z telefonem

- **Bluetooth Low Energy** - status (liczba nagrań, błędy, zegar), konfiguracja (próg AI, liczba klatek, czasy) i komendy (wybudzenie, uśpienie, test detekcji, włączenie Wi-Fi). Urządzenie: [`ble_service.cpp`](../hardware/firmware/camera_trap_fw/ble_service.cpp), aplikacja: [`ble_camera_service.dart`](../lib/data/camera/ble_camera_service.dart), [`camera_protocol.dart`](../lib/data/camera/camera_protocol.dart). Opis protokołu: [hardware/README.md, sekcja 5](../hardware/README.md#5-protokół-ble).
- **Wi-Fi** - na żądanie urządzenie uruchamia punkt dostępowy i strumień MJPEG do ustawienia kadru. Urządzenie: [`wifi_stream.cpp`](../hardware/firmware/camera_trap_fw/wifi_stream.cpp), aplikacja: [`mjpeg_decoder.dart`](../lib/data/stream/mjpeg_decoder.dart), [`live_view_cubit.dart`](../lib/state/live_view_cubit.dart).

## 5. Model AI

Na urządzeniu działa **YOLOv8n (192 px, kwantyzacja INT8)**, dotrenowany na klatkach z ok. 3500 nagrań z badań terenowych z etykietami od doktorantki. Spośród małych modeli testowanych na module Grove ten dawał najlepsze wyniki na zbiorze testowym 296 nagrań. Model wgrywa się na Grove przez SenseCraft AI. Klasy liczone jako „zwierzę” ustawia się w `config.h`.

## 6. Aplikacja mobilna

Flutter, zarządzanie stanem Bloc/Cubit ([`lib/state`](../lib/state)).

- lista kamer i lokalna baza SQLite ([`lib/data/database`](../lib/data/database)),
- wyszukiwanie urządzeń z siłą sygnału, połączenie, status i konfiguracja ([`nearby_devices_screen.dart`](../lib/features/nearby/view/nearby_devices_screen.dart), [`configuration_screen.dart`](../lib/features/configuration/view/configuration_screen.dart)),
- podgląd kadru na żywo przez Wi-Fi ([`lib/features/live_view`](../lib/features/live_view)),
- nawigacja do kamery: zapis lokalizacji GPS, kompas i tryb ciepło-zimno po sile sygnału Bluetooth ([`lib/features/navigation`](../lib/features/navigation)),
- motyw nocny w odcieniach czerwieni, który nie psuje adaptacji wzroku do ciemności ([`app_theme.dart`](../lib/core/theme/app_theme.dart)).

## 7. Analiza po zgraniu karty

Nagrania można przeanalizować na komputerze aplikacją z modelem SpeciesNet ([`animal_recognition`](https://github.com/m-c-j/animal_recognition)). Dla każdego filmu zapisuje do pliku Excel, czy wykryto małe zwierzę, i podaje rozpoznany gatunek. Aplikacja przyjmuje pliki wideo i w projekcie służyła do analizy nagrań z badań terenowych, więc zdjęcia z fotopułapki trzeba przed analizą złożyć w film. Klasyfikacja gatunków nie działa na urządzeniu, bo badacze i tak przeglądają nagrania ręcznie, a na fotopułapce wystarczy decyzja „zwierzę / brak”. Szczegóły: [pełna dokumentacja, sekcja 4](dokumentacja.md#aplikacja-do-rozpoznawania-zwierząt).

## 8. Ograniczenia prototypu

- Powerbank może się wyłączyć przy bardzo małym poborze w czasie snu i nie podaje poziomu naładowania. Docelowo zastąpiłyby go ogniwa Li-ion ze stabilizatorem ([szczegóły](../hardware/README.md#3-zasilanie-z-powerbanku--przeczytaj-przed-testem-w-terenie)).
- Moduł Grove jest zasilany cały czas, a diody IR nie są sterowane przez ESP32. Docelowo do obu potrzebny jest przełącznik zasilania (MOSFET).
- Od ruchu do pierwszej klasyfikacji mija ułamek sekundy (0,1-0,3 s na klatkę), więc bardzo szybkie zwierzę może zdążyć wyjść z kadru.

## 9. Uruchomienie

- Firmware: [kompilacja](../hardware/README.md#4-kompilacja-arduino-ide-2x) i [test w domu](../hardware/README.md#6-test-w-domu). Tester BLE z komputera: [`ble_test.py`](../hardware/tools/ble_test.py).
- Aplikacja: `flutter pub get`, potem `flutter run` na telefonie z Androidem, albo gotowy plik APK z zakładki [Releases](https://github.com/MichWnek/IoT_camera_interface_app/releases).
- Krok po kroku: [pełna dokumentacja, sekcje 3-5](dokumentacja.md#3-firmware).

## 10. Rozwiązania rozważane, ale nieużyte

Wysyłka nagrań przez LTE do chmury, analiza różnicowa klatek bez czujnika PIR, platforma Rockchip RV1103, sam ESP32 bez akceleratora AI, czujniki odbiciowe, MegaDetector i SpeciesNet jako filtr na urządzeniu, klasyfikatory MobileNet i FOMO oraz nagrywanie przed detekcją. Powody odrzucenia: [pełna dokumentacja, sekcja 6](dokumentacja.md#6-rozwiązania-rozważane-ale-nieużyte).

## 11. Wkład członków zespołu

| Osoba | Wkład |
|---|---|
| Stanisław Ptaszyński | koordynacja, kontakt z prowadzącym i doktorantkami, pozyskanie danych, dokumentacja i prezentacja |
| Paweł Barnaś | projekt i druk 3D obudowy, montaż, testy szczelności |
| Igor Walasek | dobór i testy czujnika PIR, testy BLE, wgranie modelu na Grove |
| Kacper Gałczyk | dobór sprzętu, firmware ([`hardware/`](../hardware)), schemat elektroniczny |
| Maciej Kochan | analiza nagrań SpeciesNetem, baza danych w aplikacji ([`lib/data/database`](../lib/data/database)), aplikacja SpeciesNet na komputer ([`animal_recognition`](https://github.com/m-c-j/animal_recognition)) |
| Miłosz Gibała | porównanie modeli, dotrenowanie i kwantyzacja YOLOv8n |
| Michał Wnęk | specyfikacja i implementacja aplikacji mobilnej ([`lib/`](../lib)) |

Szczegóły: [pełna dokumentacja, sekcja 8](dokumentacja.md#8-wkład-członków-zespołu).

## 12. Prototyp

![Prototyp fotopułapki](fotopulapka_zdjecie.jpg)
