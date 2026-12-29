# AEGIS – SoC Data Acquisition and Control

![Simulation](https://github.com/nguyen-quoc-truong/aegis-soc/actions/workflows/simulation.yml/badge.svg?branch=feature/sample-dma)
Course project for **System-on-Chip Practice**, Faculty of Electronics and Telecommunications, University of Science, Vietnam National University Ho Chi Minh City.

| Item | Detail |
|---|---|
| Assigned topic | SoC – Data Acquisition and Control (SPI ADC, PWM and I2C) |
| Project name | AEGIS (Acquisition Engine with Guarded Intelligent Switching) |
| Instructor | Nguyen Nhu Hoang |
| Semester | Semester 1, 2026 |
| Group | 11 |
| Board | Terasic DE10-Standard (Cyclone V 5CSXFC6D6F31C6) |
| Tools | Quartus Prime Lite 18.1, Platform Designer, ModelSim, Nios II Software Build Tools for Eclipse |

## 1. Project Description

The project builds a small SoC on the DE10-Standard board that measures an analog signal, controls a PWM output in a closed loop, and protects the output with a hardware fail-safe. The PWM output is wired back to an ADC input (loopback), so the system can measure its own output without external sensors. A proportional-integral controller on the Nios II processor keeps the measured value at a setpoint chosen with the switches. If the measured value exceeds a threshold, a custom hardware block turns the PWM output off without waiting for the processor.

## 2. Requirements and Approach

| Course requirement | Approach in this project |
|---|---|
| Hardware design (custom IP) | `aegis_data_acquisition_controller`: Avalon Memory-Mapped IP with an SPI controller for the on-board LTC2308 ADC, averager, FIFO, DMA master, PWM generator, threshold comparator with fail-safe, fault logger |
| System integration (existing IP) | Nios II processor, on-chip memory, JTAG UART, interval timer, parallel input/output, system ID, Avalon I2C master |
| Firmware | Drivers for the custom IP, proportional-integral control loop, interrupt handling, OLED display over I2C |
| Application | On-board display (OLED, seven-segment displays, LEDs) and a Python desktop application for monitoring and setpoint control |

## 3. System Overview

Detailed register definitions are in [docs/register_map.md](docs/register_map.md).

### Board Connections

| Signal | Board pin | Use |
|---|---|---|
| KEY[0] | KEY0 | System reset |
| KEY[3:1] | KEY1 to KEY3 | KEY1 and KEY2: setpoint up and down by 100 mV; KEY3: clear fault, otherwise start or stop the control loop |
| SW[9:0], LEDR[9:0] | SW0 to SW9, LEDR0 to LEDR9 | SW9 at reset: board test mode; SW0: HEX shows setpoint instead of measured value; LEDR0 run, LEDR1 fault, LEDR2 to LEDR4 fault source, LEDR9 setpoint shown |
| HEX0 to HEX5 | Seven-segment displays | Measured value and status |
| ADC_CONVST, ADC_SCLK, ADC_DIN, ADC_DOUT | On-board LTC2308 | Analog input |
| GPIO[3:0] | GPIO header, GPIO_0 to GPIO_3 | PWM outputs (channel 0 to 3) |
| GPIO[4] | GPIO header, GPIO_4 | I2C SCL (open-drain, weak pull-up) |
| GPIO[5] | GPIO header, GPIO_5 | I2C SDA (open-drain, weak pull-up) |

The loopback uses an RC low-pass filter (10 kOhm, 1 uF) from GPIO_0 to ADC input 0.

## 4. Progress

| Phase | Content | Status |
|---|---|---|
| 1 | Project setup, base Nios II system | Done (version 0.1.0) |
| 2 | Custom IP register-transfer level design and ModelSim simulation (160 checks) | Done |
| 3 | IP packaging, Platform Designer integration, I2C master, timing constraints | Done |
| 4 | Firmware: drivers, control loop, interrupts, fail-safe, OLED | Done |
| 5 | Board validation and closed-loop measurements | Done for version 1.0.0; DMA measurements pending |
| 6 | Desktop application | Done |
| 7 | Report and demonstration | In progress |

## 5. Repository Structure

| Path | Content |
|---|---|
| `docs/` | Register map, diagrams, simulation results, report material |
| `hardware/ip/aegis_data_acquisition_controller/rtl/` | Verilog source of the custom IP |
| `hardware/ip/aegis_data_acquisition_controller/simulation/` | Testbenches and ModelSim scripts |
| `hardware/ip/aegis_data_acquisition_controller/software/` | C register header for the IP |
| `hardware/quartus/` | Quartus project, Platform Designer system, top-level |
| `hardware/quartus/software/` | Nios II application and board support package (Eclipse workspace) |
| `pc_application/` | Python desktop application |

## 6. How to Build

### Hardware

1. Open `hardware/quartus/aegis_top.qpf` in Quartus.
2. Open `aegis_system.qsys` in Platform Designer and click **Generate HDL**. If **AEGIS Data Acquisition Controller** is missing from the IP Catalog, add `hardware/ip/aegis_data_acquisition_controller` under **Tools > Options > IP Search Paths**.
3. Run **Processing > Start Compilation**.
4. Program `output_files/aegis_top.sof` with the Programmer.

### Firmware

1. Start Eclipse with the workspace `hardware/quartus/software`.
2. Select **File > Import > General > Existing Projects into Workspace** and import `aegis_app` and `aegis_app_bsp`.
3. Right-click `aegis_app_bsp` and select **Nios II > Generate BSP** to regenerate the board support package.
4. Build `aegis_app`, then select **Run As > Nios II Hardware**.

### Simulation

```
cd hardware/ip/aegis_data_acquisition_controller/simulation
vsim -do run_<module>.do
```
GitHub Actions runs all testbenches with Icarus Verilog on every push (`.github/workflows/simulation.yml`).

## 7. Team

| Number | Name | Student ID | Phase 2: IP design | Phases 3 to 7 |
|---|---|---|---|---|
| 1 | Nguyễn Hoàng Tùng | 19200559 | `averager`, `synchronous_fifo` | PC monitoring application (#30), serial protocol review (#23) |
| 2 | Lê Văn Tiềm | 20200359 | Base system extension, IP packaging, firmware drivers, lab preparation | OLED driver and status screen (#28), board bring-up (#31), slides and demo video (#34) |
| 3 | Phạm Hoàng Gia Bảo | 21200270 | `aegis_data_acquisition_controller` top-level, Avalon interface, top-level testbench | Key, seven-segment and LED interface (#27), project report (#33), slides and demo video (#34) |
| 4 | Nguyễn Quốc Trường | 22200172 | `ltc2308_spi_controller`, LTC2308 behavioral model | Repository maintainer; system integration and I2C master (#10, #21), board test application (#22), serial protocol (#23), driver (#24), PI control loop (#25), telemetry and commands (#29), board bring-up (#31) |
| 5 | Giang Trọng Nhân | 22200112 | `pwm_generator`, `fault_controller` | Fault interrupt and fail-safe recovery (#26), closed-loop measurements (#32), project report (#33) |

Issue numbers refer to the GitHub issues of this repository, where the current status of each task is tracked.

## 8. Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for the Git workflow and coding guidelines, and [CHANGELOG.md](CHANGELOG.md) for the version history.
