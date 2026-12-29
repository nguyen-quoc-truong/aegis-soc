# Changelog

All notable changes to this project are documented in this file. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- `sample_dma_writer`: Avalon master that packs two raw samples into one 32-bit word and writes them to a circular buffer, with half and full events and a lost-sample counter; self-checking testbench (25 checks)
- Two-channel scanning in `aegis_data_acquisition_controller`: channel 0 feeds the control loop while a second channel measures an external source; `tb_aegis_dma` checks DMA and scanning on the complete IP (12 checks)
- `sample_memory`: 32 KB on-chip memory for the DMA buffer
- `RECORD` command (`aegis_recorder`): 8000 consecutive raw samples of one channel recorded by the DMA
- `BENCHMARK` command (`aegis_benchmark`): lost samples, processor load and missed control periods for CPU, FIFO and DMA sampling
- `STREAM` command (`aegis_stream`): continuous recording with two alternating buffers, live minimum, maximum, mean and frequency, overrun detection
- `REACTION` command (`aegis_reaction`): processor reaction time of up to 1000 threshold faults, histogram and CSV export in `aegis_monitor.py`
- `aegis_monitor.py`: window with the waveform and spectrum of a recording, CSV export of the samples, buttons for `RECORD` and `BENCHMARK`

### Changed

- Register map version 1.2 and serial protocol version 1.3
- INTERRUPT_ENABLE and INTERRUPT_STATUS widened to 5 bits; the fault interrupt clears only its own flag
- `aegis_monitor.py`: every command fits on one row, which leaves more space for the messages

## [1.0.0] - 2026-12-22

### Added

- Signal Tap configuration `aegis_signal_tap.stp`: LTC2308 pins (CONVST, SCLK, SDI, SDO) and PWM channel 0 sampled at 50 MHz, 4096 samples, trigger on the rising edge of CONVST
- Lab procedure `docs/lab_procedure.md` for the first board session: wiring, FPGA programming, firmware download, board test, Signal Tap capture, serial protocol test, result tables and troubleshooting
- `aegis_oled` driver for the 0.96 inch SSD1306/SSD1315 OLED over the Avalon I2C master (address detection 0x3C/0x3D, 100 kHz, 5x7 font from space to Z, text and right-aligned numbers)
- OLED status screen in the control firmware: state, setpoint, measured value, duty and fault source, refreshed every 200 ms; the firmware runs without a display if none is detected
- `pc_application/telemetry_logger.py`: records TELEMETRY through `nios2-terminal`, runs a setpoint step scenario, saves CSV and computes rise time, overshoot, settling time and steady-state error; offline mode for saved captures; sample session for testing without a board
- `aegis_user_interface`: key interrupt (IRQ 2) with processing in the main loop; KEY1/KEY2 change the setpoint by 100 mV (limited to 300 to 3000 mV), KEY3 clears a fault or starts and stops the control loop; HEX3 to HEX0 show the measured value or the setpoint (SW0); LEDR show run, fault and fault source
- `aegis_fault`: fault interrupt (IRQ 0) stops the control loop immediately and measures the processor reaction time from FAULT_TIME to interrupt entry; default safety threshold 3200 mV at start-up; reaction time shown on the OLED
- `CAPTURE` command: setpoint step captured from the IP FIFO (256 averages at 160 us, 41 ms window) and sent as a CAPTURE block; `telemetry_logger.py --mode capture` saves and analyzes the captures; sample capture session for testing without a board
- PC monitoring application `pc_application/aegis_monitor.py` (Tkinter and Matplotlib): connection through `nios2-terminal`, real-time plot of setpoint, measured value and duty, buttons for every protocol command, CSV logging, offline replay of recorded sessions; simulated sample session and `pc_application/README.md`
- `aegis_monitor.py`: Matplotlib navigation toolbar for zoom, pan and saving the plot
- `pc_application/steady_state.py`: minimum, maximum and mean of the measured value for each setpoint in a telemetry CSV file

### Changed

- Serial protocol version 1.1: default thresholds documented
- `telemetry_logger.py`: step scenario waits 5 s at 500, 1000, 1650, 2500 and 3000 mV; capture scenario covers 500 to 1500, 1500 to 2500 and 2500 to 1000 mV

### Fixed

- `aegis_monitor.py`: the plot is cleared when the board resets

## [0.2.0] - 2026-12-07

### Added

- Register map specification version 1.0 for `aegis_data_acquisition_controller`
- C register header `aegis_data_acquisition_controller_registers.h`
- Team roles and responsibilities in README
- Naming rule (full words, no abbreviations) in CONTRIBUTING
- `ltc2308_spi_controller` with LTC2308 behavioral model and self-checking testbench (18 test cases)
- `averager` (2^N sample average using accumulate and shift) with self-checking testbench (15 test cases)
- `synchronous_fifo` (256 entries, show-ahead read) with self-checking testbench (20 test cases)
- `pwm_generator` (glitch-free period and duty update, force-off input) with self-checking testbench (10 test cases)
- `fault_controller` (threshold comparator, latched fault flags, first-event time and value log) with self-checking testbench (22 test cases)
- `aegis_data_acquisition_controller` top-level (Avalon-MM register interface, sample timer, read side effects on the second read cycle, interrupt logic, four PWM channels with fail-safe) with self-checking testbench (38 test cases)
- Platform Designer component for `aegis_data_acquisition_controller` and project IP search path
- System integration: data acquisition controller (IRQ 0), `control_timer` 1 ms interval timer (IRQ 1), `key` PIO with falling-edge capture (IRQ 2), `hex_low` and `hex_high` PIOs for six seven-segment displays, `system_id`
- Timing constraints `aegis_top.sdc`: 50 MHz system clock, JTAG clock and I/O exceptions
- `i2c_master` (Avalon I2C master, IRQ 3) on GPIO[4] (SCL) and GPIO[5] (SDA) with open-drain outputs and weak pull-ups, for the OLED display
- Board bring-up test application `aegis_board_test.c`: system ID check, PWM duty sweep with measured and expected ADC values, seven-segment display, key test for software fault and fault clear
- Serial protocol specification `docs/serial_protocol.md` (version 1.0) between the firmware and the PC application
- `aegis_driver` C driver for the data acquisition controller: initialization, enable control with read-modify-write, ADC and PWM configuration, thresholds, average and raw sample, FIFO, fault log, software fault and fault clear, interrupt control
- PI control loop `aegis_control` on the 1 ms `control_timer` interrupt: integer arithmetic with gains scaled by 1000 (default proportional 300, integral 30), output limited to the PWM period, anti-windup, stop on fault
- `aegis_main.c`: start-up mode selection (SW9 on at reset runs the board test), control firmware with periodic status output
- `aegis_protocol`: firmware side of the serial protocol version 1.0 (INFO, TELEMETRY at a configurable rate, FAULT, OK and ERROR replies; SET, GAIN, THRESHOLD, RUN, STOP, CLEAR, RATE and STATUS commands) with non-blocking JTAG UART reception

### Changed

- Rename directories: `hw` to `hardware`, `aegis_daq_ctrl` to `aegis_data_acquisition_controller`, `sim` to `simulation`
- Rename Platform Designer instances (`sw` to `switch`, `onchip_mem` to `onchip_memory`) and exports (`clock`, `led`, `switch`)
- Rename the `aegis_system` instance in `aegis_top` to `aegis_system_instance`
- Update the board support package settings and the base test application for the new names
- Rewrite README and CONTRIBUTING with the new directory structure
- Register map version 1.1: SCK frequency changed from 2.5 MHz to 12.5 MHz
- `aegis_top` exposes HEX0 to HEX5, the LTC2308 ADC pins and GPIO[3:0] for the four PWM outputs
- Move the JTAG UART interrupt to IRQ 5 so the data acquisition controller has the highest priority
- Regenerate the board support package for the new system
- README: board connection table, updated progress, IP search path note, Avalon I2C master in scope, direct memory access controller removed from scope, `pc_app/` renamed to `pc_application/`
- `aegis_board_test.c` uses `aegis_driver` instead of direct register access
- `aegis_board_test.c`: `main` renamed to `board_test_run`, called from `aegis_main.c` when SW9 is on
- The control firmware starts in the STOP state and waits for the RUN command; the temporary status printout is replaced by TELEMETRY
- README team table extended with the assignments for phases 3 to 7
- Serial protocol version 1.2: CAPTURE command and reply block

### Fixed

- Firmware no longer stops responding to keys and display updates when no terminal reads the JTAG UART (TELEMETRY skipped, FAULT delayed until the write buffer has space)

## [0.1.0] - 2026-11-11

### Added

- Quartus project `aegis_top` for the DE10-Standard board (5CSXFC6D6F31C6)
- Platform Designer system `aegis_system`: Nios II/e processor, 128 KB on-chip memory, JTAG UART, 10-bit LED and switch parallel input/output
- Nios II base test application (LED chaser)
- Repository standards: README, contributing guidelines, changelog, pull request and issue templates

### Fixed

- I/O standard assignments not applied to `aegis_top`
- Switch input width mismatch in `aegis_top`