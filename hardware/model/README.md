# Fotopułapka v4 – YOLOv8n (192 px, 1 klasa „animal”) na Grove Vision AI V2

Model wgrywa się przez firmware Himax tflm_yolov8_od z łatką z tego folderu.

## Pliki

| Plik | Do czego |
|---|---|
| `yolov8n_ft_v4_192_int8_vela.tflite` | **ten idzie na płytkę** (po Veli, Ethos-U55-64; 816 KiB SRAM, 263 operatory na NPU, ok. 54 ms) |
| `fotopulapka_v4_tflm_yolov8_od.patch` | łatka do repo Himax `Seeed_Grove_Vision_AI_Module_V2` (letterbox 192×144, dekodowanie wyjścia [1,5,756], log `V4 max=..%`) |
| `yolov8n_ft_v4_192_int8.tflite` | ten sam model INT8 przed Velą – do porównań na PC |
| `yolov8n_ft_v4_192.onnx` | model źródłowy (wejście 1×3×192×192, wyjście 1×5×756) |

## Budowa i wgranie (macOS, jak dla MDv6)

```bash
cd ~/grove-sdk/Seeed_Grove_Vision_AI_Module_V2
git checkout -- EPII_CM55M_APP_S          # zdjąć łatkę MDv6, jeśli była nałożona
git apply /ścieżka/do/fotopulapka_v4_tflm_yolov8_od.patch
cd EPII_CM55M_APP_S && gmake clean && gmake          # GNU make 4.4, Arm GNU toolchain 13.2
cd ../we2_image_gen_local
cp ../EPII_CM55M_APP_S/obj_epii_evb_icv30_bdv10/gnu_epii_evb_WLCSP65/EPII_CM55M_gnu_epii_evb_WLCSP65_s.elf input_case1_secboot/
./we2_local_image_gen_macOS_arm64 project_case1_blp_wlcsp.json
cd ..
cp /ścieżka/do/yolov8n_ft_v4_192_int8_vela.tflite model_zoo/v4_192_vela.tflite     # ścieżka bez spacji!
python xmodem/xmodem_send.py --port=/dev/cu.usbmodem5B790821901 --baudrate=921600 --protocol=xmodem \
  --file=we2_image_gen_local/output_case1_sec_wlcsp/output.img \
  --model="model_zoo/v4_192_vela.tflite 0xB7B000 0x00000"
```

Przy „Please press reset button!!” wcisnąć RST, po zakończeniu jeszcze raz RST.
Znane pułapki: port zajęty przez SenseCraft w Chrome (zamknąć kartę), spacja w ścieżce modelu,
podanie adresu XIP zamiast przesunięcia `0xB7B000`.

## Budowa i wgranie (Windows, CMD)

Wg README repozytorium Himax. Jednorazowo:
- `make` z https://github.com/xpack-dev-tools/windows-build-tools-xpack/releases (dodać `bin` do PATH),
- Arm GNU Toolchain 13.2: `arm-gnu-toolchain-13.2.rel1-mingw-w64-i686-arm-none-eabi.zip`, rozpakować i dodać jego `bin` do PATH,
- Git i Python, potem `pip install -r xmodem\requirements.txt` (xmodem, pyserial),
- jeśli Windows nie widzi płytki jako portu COM: sterownik ze strony https://wiki.seeedstudio.com/grove_vision_ai_v2/#driver (CH343).

```bat
git clone --recursive https://github.com/HimaxWiseEyePlus/Seeed_Grove_Vision_AI_Module_V2.git
cd Seeed_Grove_Vision_AI_Module_V2
git apply C:\sciezka\do\fotopulapka_v4_tflm_yolov8_od.patch
cd EPII_CM55M_APP_S
make clean
make
cd ..\we2_image_gen_local
copy ..\EPII_CM55M_APP_S\obj_epii_evb_icv30_bdv10\gnu_epii_evb_WLCSP65\EPII_CM55M_gnu_epii_evb_WLCSP65_s.elf input_case1_secboot\
we2_local_image_gen.exe project_case1_blp_wlcsp.json
cd ..
copy C:\sciezka\do\yolov8n_ft_v4_192_int8_vela.tflite model_zoo\v4_192_vela.tflite
python xmodem\xmodem_send.py --port=COM5 --baudrate=921600 --protocol=xmodem --file=we2_image_gen_local\output_case1_sec_wlcsp\output.img --model="model_zoo\v4_192_vela.tflite 0xB7B000 0x00000"
```

`COM5` zamienić na port płytki (Menedżer urządzeń → Porty COM). Ścieżki bez spacji i polskich znaków.
Przed wysyłką zamknąć Tera Term / kartę SenseCraft w przeglądarce (zajmują port).

## Co sprawdzić na płytce

1. Log po starcie: `initial done` (a nie `Failed to add Arm NPU support` / błąd `AllocateTensors`).
2. W każdej klatce `V4 max=NN% det=K`; detekcje jako `V4 det[i] animal score=NN% box=x,y,w,h`.
3. Czas cyklu (`algo_tick`) – oczekiwane ok. 54 ms inferencji + kamera i skalowanie.
4. Próg: domyślnie `V4_SCORE_THR 0.10f` w łatce (filmy testowe: ok. 70% filmów ze zwierzęciem, 27% pustych z alarmem;
   0,15 → 59% / 18%). Trzeba go dobrać w terenie; zmiana wymaga przebudowania firmware.

Model dobrze działa na nocnych gryzoniach w miejscach podobnych do treningowych; w dzień (wiewiórki, zające)
nie jest lepszy od prostej reguły ruchu.

## Powrót do SenseCraft

Wgrać `Seeed_SenseCraft_AI_2023_12_19T183401_402.img` przez `xmodem_send.py` bez `--model`
(na Windows tak samo, tylko `--port=COMx`).



English below

# Camera trap v4 - YOLOv8n (192 px, 1 class "animal") on Grove Vision AI V2

The model is flashed through the Himax `tflm_yolov8_od` firmware with the patch from this folder.

## Files

| File | Purpose |
|---|---|
| `yolov8n_ft_v4_192_int8_vela.tflite` | **this one goes on the board** (after Vela, Ethos-U55-64; 816 KiB SRAM, 263 operators on the NPU, approx. 54 ms) |
| `fotopulapka_v4_tflm_yolov8_od.patch` | patch for the Himax repository `Seeed_Grove_Vision_AI_Module_V2` (letterbox 192×144, decoding of the [1,5,756] output, log `V4 max=..%`) |
| `yolov8n_ft_v4_192_int8.tflite` | the same INT8 model before Vela - for comparisons on a PC |
| `yolov8n_ft_v4_192.onnx` | source model (input 1×3×192×192, output 1×5×756) |

## Build and flash (macOS)

```bash
cd ~/grove-sdk/Seeed_Grove_Vision_AI_Module_V2
git checkout -- EPII_CM55M_APP_S          # remove a previously applied patch, if any
git apply /path/to/fotopulapka_v4_tflm_yolov8_od.patch
cd EPII_CM55M_APP_S && gmake clean && gmake          # GNU make 4.4, Arm GNU toolchain 13.2
cd ../we2_image_gen_local
cp ../EPII_CM55M_APP_S/obj_epii_evb_icv30_bdv10/gnu_epii_evb_WLCSP65/EPII_CM55M_gnu_epii_evb_WLCSP65_s.elf input_case1_secboot/
./we2_local_image_gen_macOS_arm64 project_case1_blp_wlcsp.json
cd ..
cp /path/to/yolov8n_ft_v4_192_int8_vela.tflite model_zoo/v4_192_vela.tflite     # path without spaces!
python xmodem/xmodem_send.py --port=/dev/cu.usbmodem5B790821901 --baudrate=921600 --protocol=xmodem \
  --file=we2_image_gen_local/output_case1_sec_wlcsp/output.img \
  --model="model_zoo/v4_192_vela.tflite 0xB7B000 0x00000"
```

When "Please press reset button!!" appears, press RST, and press RST again when finished.
Known pitfalls: port occupied by SenseCraft in Chrome (close the tab), a space in the model path,
giving the XIP address instead of the offset `0xB7B000`.

## Build and flash (Windows, CMD)

According to the README of the Himax repository. One-time setup:
- `make` from https://github.com/xpack-dev-tools/windows-build-tools-xpack/releases (add `bin` to PATH),
- Arm GNU Toolchain 13.2: `arm-gnu-toolchain-13.2.rel1-mingw-w64-i686-arm-none-eabi.zip`, unpack and add its `bin` to PATH,
- Git and Python, then `pip install -r xmodem\requirements.txt` (xmodem, pyserial),
- if Windows does not see the board as a COM port: driver from https://wiki.seeedstudio.com/grove_vision_ai_v2/#driver (CH343).

```bat
git clone --recursive https://github.com/HimaxWiseEyePlus/Seeed_Grove_Vision_AI_Module_V2.git
cd Seeed_Grove_Vision_AI_Module_V2
git apply C:\path\to\fotopulapka_v4_tflm_yolov8_od.patch
cd EPII_CM55M_APP_S
make clean
make
cd ..\we2_image_gen_local
copy ..\EPII_CM55M_APP_S\obj_epii_evb_icv30_bdv10\gnu_epii_evb_WLCSP65\EPII_CM55M_gnu_epii_evb_WLCSP65_s.elf input_case1_secboot\
we2_local_image_gen.exe project_case1_blp_wlcsp.json
cd ..
copy C:\path\to\yolov8n_ft_v4_192_int8_vela.tflite model_zoo\v4_192_vela.tflite
python xmodem\xmodem_send.py --port=COM5 --baudrate=921600 --protocol=xmodem --file=we2_image_gen_local\output_case1_sec_wlcsp\output.img --model="model_zoo\v4_192_vela.tflite 0xB7B000 0x00000"
```

Replace `COM5` with the board's port (Device Manager → Ports (COM & LPT)). Paths without spaces or non-ASCII characters.
Before flashing, close Tera Term / the SenseCraft tab in the browser (they occupy the port).

## What to check on the board

1. Log after startup: `initial done` (not `Failed to add Arm NPU support` / an `AllocateTensors` error).
2. In each frame `V4 max=NN% det=K`; detections as `V4 det[i] animal score=NN% box=x,y,w,h`.
3. Cycle time (`algo_tick`) - approx. 54 ms of inference expected, plus camera and scaling.
4. Threshold: by default `V4_SCORE_THR 0.10f` in the patch (test videos: approx. 70% of videos with an animal, 27% of empty ones with an alarm;
   0.15 → 59% / 18%). It has to be tuned in the field; changing it requires rebuilding the firmware.

The model works well on rodents at night in places similar to the training ones; during the day (squirrels, hares)
it is not better than a simple motion rule.

## Back to SenseCraft

Flash `Seeed_SenseCraft_AI_2023_12_19T183401_402.img` with `xmodem_send.py` without `--model`
(on Windows the same, just with `--port=COMx`).
