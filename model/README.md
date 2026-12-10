# Model AI: YOLOv8n dotrenowany (v4, 192 px, INT8)

Detektor „zwierzę / brak zwierzęcia” dla modułu **Grove Vision AI V2** (NPU Arm Ethos-U55).
Model sprawdza klatki po wybudzeniu przez PIR, a firmware na tej podstawie decyduje,
czy nagrywać ([`camera_grove.cpp`](../hardware/firmware/camera_trap_fw/camera_grove.cpp)).

![Przykładowe detekcje modelu na nagraniach z fotopułapki](img/przyklady_detekcji.jpg)

*Przykłady z filmów testowych (wiewiórki i nornica w dzień, myszy w podczerwieni w nocy).
Liczba przy ramce to pewność modelu.*

## Pliki

| Plik | Rozmiar | Do czego |
|---|---|---|
| [`yolov8n_ft_v4_192_int8_vela.tflite`](yolov8n_ft_v4_192_int8_vela.tflite) | 3,1 MB | **wgrywany na Grove** (skompilowany przez Arm Vela pod Ethos-U55) |
| [`yolov8n_ft_v4_192_int8.tflite`](yolov8n_ft_v4_192_int8.tflite) | 3,3 MB | ten sam model INT8 przed Velą, do testów na PC |
| [`yolov8n_ft_v4_192.pt`](yolov8n_ft_v4_192.pt) | 6,5 MB | wagi FP32 (Ultralytics), do dalszego trenowania i eksportu |
| [`SHA256SUMS.txt`](SHA256SUMS.txt) | | sumy kontrolne |

## Parametry

| | |
|---|---|
| Architektura | YOLOv8n (Ultralytics 8.4), start z wag COCO |
| Klasy | **1**: `animal` |
| Wejście | `1×192×192×3`, int8, RGB (skala 1/255, punkt zerowy −128) |
| Wyjście | `1×5×756`, int8: `cx, cy, w, h` (znormalizowane 0–1) + pewność klasy `animal` |
| Czas inferencji na Grove | **54 ms** (ok. 18 kl./s) [Vela, Ethos-U55-64, 400 MHz] |
| Pamięć | **816 KiB SRAM** na tensory, wagi we flashu |

## Wgranie na Grove (SenseCraft AI)

1. Otwórz [SenseCraft AI](https://sensecraft.seeed.cc/ai/) w Chrome i podłącz Grove Vision AI V2 przez USB-C.
2. Wgraj własny model (opcja wgrania własnego pliku modelu): **`yolov8n_ft_v4_192_int8_vela.tflite`**.
3. Jako nazwę klasy wpisz **`animal`**. Jest już na liście `ANIMAL_CLASS_NAMES` w
   [`config.h`](../hardware/firmware/camera_trap_fw/config.h), więc firmware nie wymaga zmian.
4. Po starcie ESP wypisuje w Serial Monitorze klasy modelu. Powinno być `0: animal  <- zwierze`.

> **Próg pewności (`ai`):** model zwraca niskie pewności, zwykle 0,1–0,8 (patrz przykłady wyżej).
> Domyślne `DEFAULT_AI_THRESHOLD 0.60` w `config.h` przepuści tylko najpewniejsze detekcje.
> Na start zalecamy **`ai` = 0,10–0,15**, ustawiane z aplikacji (konfiguracja kamery), a potem
> dostrojenie w terenie według tabeli niżej.

## Wyniki

Ocena na poziomie **filmu**: film uznajemy za „ze zwierzęciem”, jeśli model wykryje zwierzę na
którejkolwiek klatce. Etykiety pochodzą od człowieka, a żaden z filmów testowych nie był
używany w treningu.

| Zbiór testowy | AUC | Uwagi |
|---|---|---|
| Filmy 1–400 (363 filmy, 181 ze zwierzęciem) | **0,74** | kamera CAM31 (nie występuje w treningu): 0,69 |
| Filmy 1696–3389 (niezależny test, 57 ze zwierzęciem) | **0,77** [0,71–0,83] | przy 10% fałszywych alarmów wykrywa 61% filmów ze zwierzęciem |
| *dla porównania:* YOLOv8n COCO 192 (bez dotrenowania) | 0,44 / 0,76 | |

**Dobór progu** (filmy 1–400): odsetek wykrytych filmów ze zwierzęciem / odsetek pustych filmów z alarmem.

| Próg `ai` | Wykryte zwierzęta | Fałszywe alarmy |
|---|---|---|
| 0,05 | 78% | 57% |
| **0,10** | **70%** | **27%** |
| 0,15 | 59% | 18% |
| 0,20 | 53% | 16% |
| 0,30 | 42% | 7% |

![Krzywe ROC modeli INT8 dla Grove](img/roc_filmy.png)

*Krzywe ROC na filmach 1–400. Ten model to brązowa linia „FTv4 INT8 192”.*

## Dane i trening

- **Dane:** nagrania z fotopułapek z badań terenowych (1920×1080, ok. 10 s). Klatki co 0,5 s
  przeskalowane do 640×360.
- **Etykiety:** obecność zwierzęcia w filmie oznaczona przez człowieka. Ramki z MegaDetectora v5a,
  przy czym w pustych filmach klatki zostają puste nawet wtedy, gdy MegaDetector coś zgłasza
  (liście, pniaki), więc model uczy się je ignorować.
- **Podział po filmach:** trening i walidacja na filmach 401–1695, test na filmach 1–400 i 1696–3389.
- **Trening:** 80 epok, 192 px, obraz 16:9 wpisany w kwadrat z szarymi pasami (letterbox).
  Pełna kwantyzacja INT8 (wejście i wyjście int8) z kalibracją na 200 klatkach z filmów 401+,
  kompilacja Arm Vela 5.2 (`ethos-u55-64`).

Kod treningu, eksportu i oceny jest w repozytorium
[fotopulapka-iot](https://github.com/Mily063/fotopulapka-iot) (`grove_yolo/`).

## Ograniczenia

- **Małe gryzonie są na granicy rozdzielczości.** Mysz w podczerwieni zajmuje zwykle < 0,5% kadru,
  czyli przy 192 px kilka pikseli. Wersja 256 px jest dokładniejsza (AUC 0,80), ale potrzebuje
  ok. 1,45 MB SRAM i może nie zmieścić się na Grove.
- **Nowe kamery i pora roku obniżają skuteczność.** Na kamerze spoza treningu AUC spada do ok. 0,69.
  Próg trzeba kalibrować na miejscu.
- **W dzień** model nie jest wyraźnie lepszy od prostej reguły ruchu. Najlepiej działa w nocy (IR).
- Wyniki zmierzono na PC (LiteRT). Na płytce skalowanie obrazu działa trochę inaczej, co w symulacji
  obniżało AUC o ok. 0,04.
## Licencja

Model powstał przez dotrenowanie YOLOv8n firmy Ultralytics, więc wagi podlegają licencji
[AGPL-3.0](https://github.com/ultralytics/ultralytics/blob/main/LICENSE).

Autor: Miłosz Gibała.
