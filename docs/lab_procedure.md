# AEGIS Lab Procedure

Step-by-step procedure for the first board session (issue #31). Fill in the result tables during the session and copy them to `docs/board_bring_up.md` afterwards.

## 1. Before the Session (at Home)

- [ ] Laptop: Quartus Prime Lite 18.1 with Nios II Software Build Tools and the USB-Blaster II driver
- [ ] Repository on `main`, Quartus compilation done (`hardware/quartus/output_files/aegis_top.sof` present)
- [ ] Eclipse: board support package generated, `aegis_app` built (`aegis_app.elf` present)
- [ ] Components: 1 x 10 kOhm resistor, 1 x 1 uF capacitor, female-to-female and male-to-female jumper wires, OLED display (if available)
- [ ] DE10-Standard User Manual (Terasic) open on the laptop, sections GPIO and ADC

## 2. Wiring

Check every header pin number in the DE10-Standard User Manual before connecting. Never connect a 5 V pin to an ADC or GPIO signal.

| Connection | From | To |
|---|---|---|
| PWM channel 0 to RC filter | GPIO header, GPIO_0 | 10 kOhm resistor |
| RC filter output | Resistor / capacitor junction | ADC header, ADC_IN0 |
| RC filter ground | Capacitor other leg | GPIO header GND and ADC header GND |
| OLED power (optional) | GPIO header 3.3 V | OLED VCC |
| OLED ground (optional) | GPIO header GND | OLED GND |
| OLED clock (optional) | GPIO header, GPIO_4 | OLED SCL |
| OLED data (optional) | GPIO header, GPIO_5 | OLED SDA |

Quick test without components: one wire from GPIO_0 to ADC_IN0 (measurements are noisier but usable).

## 3. Program the FPGA

1. Connect the USB cable to the USB-Blaster II port of the board and power the board on.
2. Quartus: **Tools > Programmer > Hardware Setup**, select **DE-SoC [USB-1]**.
3. Click **Auto Detect**. The JTAG chain shows two devices (HPS and FPGA); if asked, select **5CSXFC6D6**.
4. Select the FPGA device (second in the chain), **Change File**, choose `output_files/aegis_top.sof`, tick **Program/Configure**, click **Start**.
5. Progress reaches 100 % (Successful).

## 4. Download the Firmware

1. Eclipse: right-click `aegis_app` > **Run As > Nios II Hardware**.
2. In the run configuration, tab **Target Connection**, click **Refresh Connections**; the processor must appear. Click **Run**.
3. If Eclipse reports a system ID mismatch, program the latest `.sof` again (section 3).

The program stays in on-chip memory until the FPGA is programmed again. KEY0 restarts it without downloading again.

## 5. Test 1 – Board Test Mode

1. Set **SW9 on**, press **KEY0**.
2. The Eclipse console prints `AEGIS board test` and `System ID: 0xae015001`, then one line every 100 ms.

| Check | Expected | Result |
|---|---|---|
| System ID | 0xae015001, no ERROR line | |
| ADC reading | No `ERROR: no new average` line | |
| HEX3 to HEX0 | Show the measured value in mV | |
| LEDR | Follow SW0 to SW8 | |
| KEY1 | Prints STATUS and FIFO_COUNT | |
| KEY2 | Prints software fault; measured value falls towards 0 mV while duty keeps increasing | |
| KEY3 | Prints fault cleared; measured value follows duty again | |

Measured versus expected values (pass if the difference is within 50 mV from 10 % to 90 %):

| Duty (%) | Expected (mV) | Measured (mV) | Difference (mV) |
|---|---|---|---|
| 10 | 330 | | |
| 25 | 825 | | |
| 50 | 1650 | | |
| 75 | 2475 | | |
| 90 | 2970 | | |

## 6. Signal Tap Capture

Run while the board test mode is active (the ADC samples continuously).

1. Quartus: **Tools > Signal Tap Logic Analyzer**, open `aegis_signal_tap.stp`.
2. **JTAG Chain Configuration**: Hardware **DE-SoC [USB-1]**, Device **@2: 5CSXFC6D6**. The status shows **Ready to acquire**.
3. Click **Run Analysis** (single capture).
4. Check one frame: CONVST high for about 1.8 us, then 12 SCK pulses at 12.5 MHz (80 ns period), channel configuration on ADC_DIN, data on ADC_DOUT.
5. Check GPIO[0]: period 20 us (1000 clock cycles).
6. Zoom on one SPI frame and save a screenshot as `docs/board/signal_tap_spi_frame.png`; save another showing several PWM periods as `docs/board/signal_tap_pwm.png`.

| Check | Expected | Result |
|---|---|---|
| CONVST high time | About 1.8 us (90 clock cycles) | |
| SCK pulses per frame | 12 | |
| SCK period | 80 ns | |
| Time between frames | 10 us (SAMPLE_DIVIDER 500) | |
| PWM period | 20 us | |

## 7. Test 2 – Control Firmware and Serial Protocol

1. Set **SW9 off**, press **KEY0**.
2. Close the Eclipse console (terminate the run, red square button) so the JTAG UART is free.
3. Start **Nios II Command Shell** and run `nios2-terminal`.
4. Press **KEY0** again to see the INFO line, then type the commands below (each followed by Enter).

| Step | Command | Expected reply / behavior | Result |
|---|---|---|---|
| 1 | (reset) | `INFO,AEGIS,0.2.0,AE015001`, then TELEMETRY in STOP | |
| 2 | `RUN` | `OK,RUN`; measured value reaches 1650 mV within about 50 ms | |
| 3 | `SET,1000` | `OK,SET`; measured value settles at 1000 mV | |
| 4 | `SET,2500` | `OK,SET`; measured value settles at 2500 mV | |
| 5 | `SET,5000` | `ERROR,OUT_OF_RANGE,SET` | |
| 6 | `RATE,5` | `OK,RATE`; TELEMETRY every 200 ms | |
| 7 | `THRESHOLD,2000,0` then `SET,2500` | `FAULT,...,HIGH,...`; state FAULT, measured value falls towards 0 | |
| 8 | `RUN` | `ERROR,NOT_ALLOWED,RUN` | |
| 9 | `CLEAR` then `STATUS` | `OK,CLEAR`, TELEMETRY in STOP | |
| 10 | `THRESHOLD,4095,0`, `SET,1650`, `RUN` | Control resumes at 1650 mV | |

Steady-state values at 20 telemetry lines per second (read 10 lines after settling):

| Setpoint (mV) | Measured minimum (mV) | Measured maximum (mV) | Duty (per mille) |
|---|---|---|---|
| 500 | | | |
| 1000 | | | |
| 1650 | | | |
| 2500 | | | |
| 3000 | | | |

## 8. Step Response Measurement

Run after Test 2, with the RC filter connected (SW9 off, firmware in STOP).

1. Close `nios2-terminal` and the Eclipse console.
2. In a command prompt:
   ```
   cd C:\Users\HP\Documents\SOC_Design\aegis-soc\pc_application
   python telemetry_logger.py --output step_response.csv
   ```
3. The script sends `RATE,50`, `SET,500`, `RUN`, then setpoints 1500, 2500 and 1000 mV (1.5 s each) and `STOP`.
4. It saves `step_response.csv` (open with Excel to plot measured value and setpoint against timestamp) and `step_response_raw.txt`, and prints rise time, overshoot, settling time and steady-state error for each step.
5. If no TELEMETRY line is recorded (the terminal does not accept piped commands on this computer): run `nios2-terminal > capture.txt`, type the same commands by hand, close it, then run `python telemetry_logger.py --parse capture.txt --output step_response.csv`.
6. Copy the printed table and the CSV file to `docs/board/`.

Resolution: TELEMETRY is limited to 50 lines per second (20 ms per sample), so rise times are coarse; overshoot and steady-state error are accurate.
High-resolution capture (IP FIFO, 160 us per sample, 41 ms window), run after the TELEMETRY measurement:

```
python telemetry_logger.py --mode capture --output step_capture.csv
```

Use it for rise time and overshoot; use the TELEMETRY measurement for the steady-state error.

## 9. Troubleshooting

| Symptom | Likely cause | Action |
|---|---|---|
| Programmer shows no hardware | USB-Blaster II driver not installed or wrong USB port | Install the driver from `quartus/drivers`, use the USB-Blaster port of the board |
| Eclipse: system ID or timestamp mismatch | Board programmed with an older `.sof` | Program `aegis_top.sof` again, then download again |
| `ERROR: no new average` | ADC not sampling | Check that the firmware enables the ADC; check Signal Tap for CONVST and SCK activity |
| Measured value always 0 or 4095 | Wiring | Check GPIO_0, ADC_IN0 and ground connections; check PWM on GPIO[0] in Signal Tap |
| Measured value oscillates in Test 2 | Gains too high | `GAIN,150,15`, then increase step by step |
| Measured value rises slowly in Test 2 | Gains too low | `GAIN,500,50` |
| `nios2-terminal` shows nothing | Eclipse console still connected | Terminate the run in Eclipse, start `nios2-terminal` again |

## 10. After the Session

- [ ] Copy the filled tables into `docs/board_bring_up.md`
- [ ] Add the wiring photo and Signal Tap screenshots to `docs/board/`
- [ ] Open issues (template Bug report) for every failed check
- [ ] Comment the results on issue #31