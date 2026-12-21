# RIM – SHAKE128 / SHAKE256 na Zynq-7000

Implementacja SHAKE128 i SHAKE256 (Keccak-f[1600]) w części programowalnej układu Zynq-7000
wraz ze środowiskiem w Vivado, które pozwala obliczyć skrót z poziomu procesora (PS).
PS zapisuje ramkę (nagłówek + wiadomość) do pamięci przez AXI-Lite, uruchamia obliczenie
i odczytuje wynik. Ścieżka danych w PL ma szerokość 64 bitów, tak jak rdzeń Keccak, bez DMA.

```mermaid
flowchart LR
    PS["<b>PS</b><br/>ARM Cortex-A9"]

    subgraph PL["PL – jedna domena zegarowa, 50 MHz"]
        direction LR
        CTRL["<b>axis_ctrl</b><br/>CTRL · COUNT<br/>STATUS · ID"]
        BIN[("<b>BRAM_IN</b><br/>1024 × 64 b")]
        RD["<b>bram_axis_reader</b><br/>słowa 64 b + tkeep"]
        KEC["<b>Keccak_wrapper</b><br/>SHAKE128/256"]
        WR["<b>write_fsm</b><br/>licznik · done"]
        BOUT[("<b>BRAM_OUT</b><br/>1024 × 64 b")]

        BIN -- "64 b" --> RD
        RD -- "AXIS 64 b" --> KEC
        KEC -- "AXIS 64 b" --> WR
        WR -- "64 b" --> BOUT
        CTRL -. "START, COUNT" .-> RD
        CTRL -. "START" .-> WR
        RD -. "running" .-> CTRL
        WR -. "done, overflow, out_count" .-> CTRL
    end

    PS == "AXI-Lite<br/>0x4000_0000" ==> CTRL
    PS == "AXI-Lite (zapis)<br/>0x4000_2000" ==> BIN
    BOUT == "AXI-Lite (odczyt)<br/>0x4000_4000" ==> PS

    classDef kec fill:#ffe9a8,stroke:#c99a00,stroke-width:2px,color:#000
    classDef mem fill:#dbeafe,stroke:#3b82f6,color:#000
    class KEC kec
    class BIN,BOUT mem
```

Linie ciągłe pokazują przepływ danych, a przerywane sygnały sterujące i statusowe.

## Mapa adresowa

| Blok | Adres bazowy | Rozmiar |
|---|---|---|
| `axis_ctrl_v3_0_0` (rejestry) | `0x4000_0000` | 4 KB |
| `bram_axil_in_0` (BRAM_IN) | `0x4000_2000` | 8 KB = 1024 słowa 64-bit |
| `bram_axil_out_0` (BRAM_OUT) | `0x4000_4000` | 8 KB = 1024 słowa 64-bit |

PS widzi obie pamięci jako ciągły bufor bajtów w kolejności little-endian i dostęp do nich
jest 32-bitowy: słowo 32-bit pod adresem `8k` to bity `[31:0]`, a pod `8k+4` bity `[63:32]`
słowa 64-bit numer `k`.

## Rejestry `axis_ctrl` (offset od `0x4000_0000`)

| Offset | Nazwa | Dostęp | Opis |
|---|---|---|---|
| `0x00` | CTRL | W | bit 0 = START (zapis `1` generuje impuls, bit sam się kasuje) |
| `0x04` | COUNT | R/W | długość ramki wejściowej **w bajtach** (nagłówek + wiadomość), 1…8192 |
| `0x08` | STATUS | R | bit 0 `running`, bit 1 `done`, bit 2 `overflow`, bity [15:4] `out_count` (liczba słów 64-bit wyniku) |
| `0x0C` | ID | R | `0xC0FFEE04` – sprawdzenie, czy wgrany jest właściwy bitstream |

## Ramka wejściowa

| Bajty | Pole | Opis |
|---|---|---|
| 0–1 (bity 15-0 nagłówka) | `L` | liczba 64-bitowych słów wyniku, 1…1024 |
| 2, bit 0 (bit 16 nagłówka) | `M` | `1` = SHAKE128, `0` = SHAKE256 |
| 2–7 (bity 63-17) | – | zarezerwowane, `0` |
| 8…COUNT-1 | wiadomość | bajty wiadomości w kolejności little-endian |

Wiadomość może mieć dowolną liczbę bajtów, od 0 do 8184. `bram_axis_reader` ustawia
`tkeep` ostatniego słowa na podstawie COUNT, więc nie trzeba niczego dopełniać.
Na wyjściu pojawia się dokładnie `L` słów 64-bit, czyli pierwsze `8·L` bajtów wyniku SHAKE.

## Procedura uruchomienia

1. Zapisz ramkę do BRAM_IN od `0x4000_2000` (słowa 32-bit, little-endian).
2. Zapisz długość ramki w bajtach do COUNT (`0x4000_0004`).
3. Zapisz `1` do CTRL (`0x4000_0000`).
4. Odpytuj STATUS (`0x4000_0008`), aż bit 1 (`done`) będzie równy `1`.
5. Odczytaj `out_count = (STATUS >> 4) & 0xFFF`, a następnie `2·out_count` słów 32-bit z BRAM_OUT od `0x4000_4000`.

`done` pozostaje ustawione do następnego START. Kolejny START wydaj dopiero po `done`, bo w trakcie przetwarzania jest ignorowany.

## Przykład – XSDB (JTAG)

SHAKE128("abc"), 32 bajty wyniku: `L = 4`, `M = 1`, COUNT = 8 + 3 = 11 bajtów.

```tcl
connect
targets 2
stop
fpga -file <projekt>.runs/impl_1/<bd>_wrapper.bit
source /tmp/xsa/ps7_init.tcl          ;# unzip <bd>_wrapper.xsa -d /tmp/xsa
ps7_init
ps7_post_config

mrd -force 0x4000000C                 ;# ID -> C0FFEE04
mwr -force 0x40002000 {0x00010004 0x00000000 0x00636261}
mwr -force 0x40000004 11              ;# COUNT = 11 bajtów
mwr -force 0x40000000 1               ;# START
mrd -force 0x40000008                 ;# STATUS -> 00000042 (done, out_count = 4)
mrd -force 0x40004000 8               ;# 2d098158 5cbf18d8 b7dda3f8 a7cbfb93 c5d59740 5fd3a626 5133b897 c82c0f94
                                      ;# = bajty 58 81 09 2d d8 18 bf 5c ... (SHAKE128("abc"))
```

Porównanie: `echo -n abc | openssl dgst -shake128 -xoflen 32`.

## Moduł SHAKE

`Keccak_wrapper.v` i `Keccak1600.sv` są dokładnymi kopiami plików z katalogu `RTL/`.
Moduł jest wstawiony do BD jako *module reference* (`Keccak_wrapper_0`) i ma interfejsy
AXI4-Stream 64 bit z `tkeep`:

```verilog
module Keccak_wrapper (
    input  wire aclk, aresetn,
    input  wire        s_axis_tvalid, input wire [7:0] s_axis_tkeep, input wire s_axis_tlast,
    input  wire [63:0] s_axis_tdata,  output wire s_axis_tready,
    output wire [63:0] m_axis_tdata,  input  wire m_axis_tready,
    output wire        m_axis_tvalid, output wire m_axis_tlast, output wire [7:0] m_axis_tkeep
);
```

Rdzeń wykonuje jedną rundę permutacji na takt (24 takty na permutację), przyjmuje jedno
słowo wiadomości na takt w stanie `ABSORB` i wysyła jedno słowo wyniku na takt w stanie `SQUEEZE`.

## Symulacja

Wektory testowe generuje `sim/gen_vectors.py` (`hashlib`) do `sim/vectors.hex`: 52 ramki,
oba warianty, pusta wiadomość, długości wokół granicy bloku (rate), wiadomości do 8184 bajtów
i wynik 1024 słów.

| Testbench | Zakres |
|---|---|
| `sim/tb_keccak.sv` | sam `Keccak_wrapper`, losowe przerwy na wejściu i losowe `m_axis_tready` |
| `sim/tb_system.sv` | cała część PL połączona jak w BD; zapis BRAM_IN, COUNT, START, STATUS i odczyt BRAM_OUT przez AXI-Lite, tak jak robi to PS; wypisuje liczbę taktów START → done |

W projekcie z `create_project.tcl` oba testbenche są w `sim_1` (domyślny top: `tb_keccak`).

## Ograniczenia i pułapki

- **Maksymalnie 8192 bajty** ramki (1024 słowa) i **1024 słowa** wyniku. Przy większym COUNT reader czyta BRAM_IN od początku. Słowa wyniku ponad 1024 nie są zapisywane, a w STATUS ustawia się `overflow`.
- **`L = 0`** nie daje wyniku, więc `done` się nie pojawi.
- **BRAM_OUT jest tylko do odczytu z PS.** Zapisy są przyjmowane, ale ignorowane, więc pamięci nie da się wyzerować. O tym, ile słów wyniku jest aktualnych, mówi tylko `out_count`.
- **COUNT = 0:** reader nie startuje, a `write_fsm` czeka na `tlast`. `done` się nie pojawi, aż wydasz START z poprawnym COUNT.
- Po zmianach tylko w PL wystarczy wgrać nowy bitstream. `ps7_init` trzeba powtórzyć dopiero po zmianie konfiguracji PS.

## Pliki

| Plik (`hdl/`) | Rola |
|---|---|
| `axis_ctrl_v3_0.v` | rejestry CTRL/COUNT/STATUS/ID (AXI-Lite) |
| `bram_axil_in.v` | BRAM_IN 1024 × 64 b: zapis z PS (AXI-Lite 32 b), odczyt przez reader (port natywny 64 b) |
| `bram_axis_reader.v` | BRAM_IN → AXI-Stream 64 bit, `tkeep` i `tlast` na ostatnim słowie |
| `Keccak_wrapper.v` | moduł SHAKE wstawiany do BD (kopia z `RTL/`) |
| `Keccak1600.sv` | rdzeń Keccak-f[1600] + padding SHAKE (kopia z `RTL/`) |
| `write_fsm.v` | AXI-Stream 64 bit → BRAM_OUT, liczy słowa, ustawia `done` i `overflow` |
| `bram_axil_out.v` | BRAM_OUT 1024 × 64 b: zapis z `write_fsm`, odczyt z PS (AXI-Lite 32 b) |

## Budowanie projektu

Projekt Vivado **nie jest trzymany w repo**. W repo są tylko źródła i skrypty Tcl,
z których projekt odtwarza się w kilka minut.

### Wymagania

- **Vivado 2025.2** – na innej wersji skrypt BD może zgłosić inne wersje IP
  (wtedy *Tools → Report → Report IP Status → Upgrade*).
- Płytka **Digilent Cora Z7-10** (`xc7z010clg400-1`).
- Board files Cora Z7-10 są **opcjonalne**. Jeśli ich nie ma, skrypt wypisze ostrzeżenie
  i użyje samego partu. Konfiguracja PS7 jest w całości w `bd/rim_proj_hw.tcl`, więc wynik
  jest taki sam. Instalacja: Vivado → *Tools → Vivado Store → Boards → Cora Z7-10*.

### Krok 1 – pobranie repo

```bash
git clone https://github.com/TomaszZebala/RIM.git
cd RIM
```

### Krok 2a – utworzenie projektu (do pracy w GUI)

Linux (terminal, w katalogu repo):

```bash
source /tools/Xilinx/2025.2/Vivado/settings64.sh   # ścieżka zależy od instalacji
vivado -mode batch -source scripts/create_project.tcl
vivado build/rim_proj.xpr                          # otwiera gotowy projekt w GUI
```

Windows / bez terminala: uruchom Vivado → *Tools → Run Tcl Script…* →
wybierz `scripts/create_project.tcl`. Projekt otworzy się sam.

Skrypt tworzy projekt w `build/`, dodaje pliki z `hdl/` i `sim/`, odtwarza block design,
generuje wrapper i ustawia go jako top. Potem *Generate Bitstream* jak zwykle.

### Krok 2b – pełny build bez GUI

```bash
vivado -mode batch -source scripts/build.tcl
```

Tworzy projekt (jeśli go nie ma), robi syntezę, implementację, bitstream i eksportuje
platformę sprzętową:

| Wynik | Ścieżka |
|---|---|
| bitstream | `build/rim_proj.runs/impl_1/rim_proj_hw_wrapper.bit` |
| platforma (Vitis/XSDB) | `build/rim_proj_hw_wrapper.xsa` |

Trwa ok. 10–15 minut.

### Odtworzenie od zera

Skrypt `create_project.tcl` nie nadpisuje istniejącego projektu. Żeby zacząć od nowa,
usuń katalog `build/` i uruchom skrypt ponownie.

### Struktura repo

| Ścieżka | Zawartość |
|---|---|
| `hdl/` | źródła Verilog/SystemVerilog (moduły wstawiane do BD jako *module reference*) |
| `sim/` | testbenche i wektory testowe SHAKE |
| `bd/rim_proj_hw.tcl` | block design zapisany jako Tcl (`write_bd_tcl`) |
| `scripts/create_project.tcl` | tworzy projekt w `build/` |
| `scripts/build.tcl` | synteza, implementacja, bitstream, eksport `.xsa` |
| `scripts/export_bd.tcl` | zapisuje zmieniony BD z powrotem do `bd/` |
| `build/` | generowany projekt Vivado, **ignorowany przez git** |

## Wprowadzanie zmian

**Kod Verilog (`hdl/`).** Projekt odwołuje się bezpośrednio do plików w `hdl/` (bez kopiowania
do `build/`), więc edycja w Vivado od razu zmienia pliki w repo. Wystarczy commit.

**Block design.** Zmiany w BD **nie** trafiają do repo automatycznie. Po zmianie, z otwartym
projektem, wpisz w konsoli Tcl Vivado (pełna ścieżka do repo):

```tcl
source /sciezka/do/RIM/scripts/export_bd.tcl
```

Skrypt nadpisze `bd/rim_proj_hw.tcl`. Potem commit tego pliku. Dobrze jest sprawdzić, czy
po usunięciu `build/` projekt odtwarza się poprawnie.

**Nowe pliki.** Nowy moduł `.v`/`.sv` wrzuć do `hdl/`. Skrypt dodaje wszystkie `*.v` i `*.sv`
z tego katalogu, a testbenche `*.sv` z `sim/` do `sim_1`. Moduł wstawiany do BD jako
*module reference* musi być w Verilogu (`.v`); moduły podrzędne mogą być w SystemVerilogu.
Ograniczenia `.xdc` wrzuć do `constrs/` (skrypt doda je, jeśli katalog istnieje).
