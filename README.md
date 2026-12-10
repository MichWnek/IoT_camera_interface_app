# Fotopułapka AI – aplikacja

Aplikacja na Androida do obsługi fotopułapek: łączy się z kamerą przez Bluetooth LE
(status, konfiguracja, polecenia), pokazuje podgląd wideo przez Wi-Fi kamery i prowadzi
z powrotem do kamery kompasem i GPS.

Protokół BLE i Wi-Fi: [`docs/app_integration.md`](docs/app_integration.md),
firmware: [`hardware/README.md`](hardware/README.md),
model AI na Grove (YOLOv8n, wyniki, wgranie): [`model/README.md`](model/README.md).

## Wymagania

- Flutter **3.47** (kanał stable), sprawdzenie: `flutter doctor`.
- Telefon z Androidem i Bluetooth LE, z włączonym **debugowaniem USB**
  (Opcje programisty), podłączony kablem. `flutter devices` powinien go pokazać.
- Emulator wystarczy do trybu testowego, ale nie do prawdziwych kamer (nie ma Bluetooth).

Pierwsze uruchomienie po pobraniu repozytorium:

```bash
flutter pub get
```

## Tryby uruchomienia

| Tryb | Polecenie | Do czego |
|---|---|---|
| **Prawdziwy sprzęt** | `flutter run` | testy z kamerą lub płytką testową |
| **Testowy** (symulowane kamery) | `flutter run --dart-define=FAKE_CAMERAS=true` | ekrany bez sprzętu |
| **Testowy + prawdziwe czujniki** | `flutter run --dart-define=FAKE_CAMERAS=true --dart-define=REAL_SENSORS=true` | nawigacja na telefonie z prawdziwym GPS i kompasem |

> **Ważne:** flagi `--dart-define` są wkompilowane w aplikację. Hot reload (`r`) ani
> hot restart (`R`) ich nie zmienia: żeby zmienić tryb, zatrzymaj aplikację (`q`) i uruchom
> `flutter run` od nowa z innymi flagami. Przycisk „Run” w VS Code nie przekazuje żadnych
> flag, czyli uruchamia tryb prawdziwego sprzętu.

### Prawdziwy sprzęt

Aplikacja łączy się z kamerami przez Bluetooth, zapisuje je w bazie na telefonie i używa
GPS oraz kompasu telefonu. Przy pierwszym uruchomieniu prosi o zgodę na Bluetooth
i lokalizację.

### Tryb testowy

- Trzy przykładowe kamery: Camera 1 i 2 mają zapisaną lokalizację, Camera 3 nie.
- Łączenie, status, konfiguracja, polecenia i podgląd wideo są symulowane.
- **Dane są tylko w pamięci:** zmiany (np. zapisana lokalizacja) znikają po zamknięciu
  aplikacji. Prawdziwa baza nie jest ruszana.
- GPS i kompas są udawane: telefon „stoi” w jednym miejscu, a kompas sam się kołysze,
  nawet gdy telefon leży na biurku. To celowe. Żeby testować nawigację naprawdę, dodaj
  `REAL_SENSORS=true`.

### Tryb testowy z prawdziwymi czujnikami

Kamery są symulowane, ale GPS i kompas są prawdziwe. Test nawigacji:

1. Otwórz **Camera 3**, poczekaj na połączenie (symulowane) i naciśnij
   **Store current location**.
2. Odejdź 100–200 m i na ekranie głównym naciśnij ikonę kompasu przy Camera 3.
3. Sprawdź, czy odległość maleje (co 10 m), a kropka celu pokazuje miejsce, z którego
   zapisano lokalizację, także gdy obracasz telefon.

Zamiast chodzić można użyć aplikacji do udawania lokalizacji (Opcje programisty →
„Wybierz aplikację do pozorowania lokalizacji”).

## Instalacja bez Fluttera (plik APK)

Osoba z zainstalowanym Flutterem buduje plik i go przesyła:

```bash
flutter build apk                                  # prawdziwy sprzęt
flutter build apk --dart-define=FAKE_CAMERAS=true  # tryb testowy
```

Plik: `build/app/outputs/flutter-apk/app-release.apk`. Na telefonie trzeba zezwolić na
instalację z nieznanych źródeł albo zainstalować przez `adb install app-release.apk`.
APK jest podpisany dedykowanym kluczem release. Release 0.1.0 dostępny w zakładce Releases

## Test z kamerą krok po kroku

1. Włącz w telefonie **Bluetooth** i **lokalizację**.
2. Na ekranie głównym naciśnij **+**. Aplikacja szuka kamer w pobliżu (nazwa `CT-XXXX`).
   Kamera zwykle śpi: **pomachaj przed czujnikiem PIR** albo poczekaj na okresowe
   rozgłaszanie (może potrwać kilka minut).
3. Wybierz kamerę z listy. Ekran kamery łączy się sam. Ikona zakładki w górnym pasku
   (**Add to my cameras**) zapisuje kamerę na ekranie głównym.
4. Polecenia na ekranie kamery:
   - **Ping** – prosty test łącza BLE (odpowiedź kamery),
   - **Test** – uruchamia testową detekcję, wynik pojawia się na ekranie,
   - **Restart** – restart kamery.
5. **Konfiguracja:** zmień suwaki i naciśnij **Apply**. Kamera odpowiada `ok:1`, a przy
   błędzie aplikacja pokazuje komunikat z kamery.
6. **Podgląd wideo:** rozwiń panel **Live view**. Aplikacja włącza Wi-Fi kamery i pokazuje
   nazwę sieci oraz hasło. Połącz telefon z tą siecią w ustawieniach Wi-Fi i wróć do
   aplikacji. Obraz idzie z `http://192.168.4.1:81/stream`. Zamknięcie panelu wyłącza
   Wi-Fi kamery.
7. **Lokalizacja:** przy połączonej kamerze **Store current location** zapisuje pozycję
   z GPS (stań przy kamerze). Potem ikona kompasu prowadzi do niej bez łączenia się.

Połączenie zostaje po wyjściu z ekranu kamery. Rozłączenie: **Disconnect** na karcie kamery
na ekranie głównym. Kamera zostawiona w trybie aktywnym sama zasypia po 5 minutach.

## Logi

Komunikaty aplikacji widać w konsoli `flutter run` albo przez `flutter logs`
(lub `adb logcat`). Przydatne przy debugowaniu firmware:

| Początek komunikatu | Znaczenie |
|---|---|
| `Camera … sent an unreadable status/reply/event` | kamera wysłała JSON, którego aplikacja nie umie odczytać (z treścią błędu) |
| `Connect failed` | połączenie BLE się nie udało |
| `Live view` | problem z Wi-Fi albo strumieniem wideo |
| `Navigation: GPS failed` | błąd GPS telefonu |

## Znane problemy

- Bez płytki Grove Vision AI firmware zgłasza gotowość kamery, a potem zrywa strumień bez
  odpowiedzi HTTP. Do poprawienia po stronie firmware.
- Kompas wskazuje północ magnetyczną, a GPS liczy kierunek od geograficznej. W Polsce to
  około 6°, czyli mniej niż błąd GPS.

## Testy automatyczne

```bash
flutter analyze
flutter test
```
