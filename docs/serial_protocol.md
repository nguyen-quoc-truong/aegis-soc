# AEGIS Serial Protocol

Version 1.3 – 2026-12-28

Text protocol between the Nios II firmware and the PC monitoring application over the JTAG UART. On the PC side the application exchanges data with the board through `nios2-terminal`.

## 1. General Rules

| Rule | Value |
|---|---|
| Physical link | JTAG UART through the USB-Blaster cable (no extra wiring) |
| Encoding | ASCII text |
| Message | One message per line, terminated by `\n` (the PC may also send `\r\n`) |
| Fields | Separated by a comma, no spaces; the first field is the message type |
| Numbers | Unsigned decimal integers; voltages in millivolts |
| Maximum line length | 64 characters including the terminator |
| Case | Message types and keywords in upper case |

Only one program can use the JTAG UART at a time. Close the Eclipse console (or stop `nios2-terminal`) before starting the PC application.

## 2. Messages from the Firmware

### 2.1 INFO

Sent once after reset.

```
INFO,<firmware_name>,<firmware_version>,<system_id>
```

| Field | Type | Example |
|---|---|---|
| firmware_name | text | `AEGIS` |
| firmware_version | text | `0.2.0` |
| system_id | hexadecimal text | `AE015001` |

### 2.2 TELEMETRY

Sent periodically (default 20 times per second, see `RATE`).

```
TELEMETRY,<timestamp>,<setpoint>,<measured>,<duty>,<state>,<fault_source>
```

| Field | Unit / values | Range |
|---|---|---|
| timestamp | milliseconds since reset | 0 to 4294967295 |
| setpoint | millivolts | 300 to 3000 |
| measured | millivolts (ADC_AVERAGE) | 0 to 4095 |
| duty | per mille of the PWM period | 0 to 1000 |
| state | `STOP`, `RUN` or `FAULT` | |
| fault_source | `NONE`, `HIGH`, `LOW` or `SOFTWARE` | |

### 2.3 FAULT

Sent once when a fault is detected (in addition to TELEMETRY).

```
FAULT,<timestamp>,<fault_source>,<value>
```

| Field | Meaning |
|---|---|
| timestamp | Fault time in milliseconds since reset, converted from the FAULT_TIME register |
| fault_source | `HIGH`, `LOW` or `SOFTWARE` |
| value | Average value in millivolts that triggered the fault (FAULT_VALUE; 0 for a software fault) |

### 2.4 OK and ERROR

Every command is answered with exactly one line.

```
OK,<command>
ERROR,<error_code>,<command>
```

| Error code | Meaning |
|---|---|
| `UNKNOWN_COMMAND` | First field is not a known command |
| `BAD_ARGUMENT` | Missing, extra or non-numeric argument |
| `OUT_OF_RANGE` | Argument outside the allowed range |
| `LINE_TOO_LONG` | Line longer than 64 characters (command field is empty) |
| `NOT_ALLOWED` | Command not allowed in the current state (for example `RUN` while in `FAULT`) |
| `TIMEOUT` | The DMA did not finish the recording within 200 ms |

### 2.5 CAPTURE

Reply to the `CAPTURE` command: the first 256 averages after a setpoint step, read from the IP FIFO.

```
CAPTURE,<timestamp>,<from>,<to>,<sample_period>,<count>
SAMPLE,<index>,<value>
...
CAPTURE_END
```

| Field | Meaning |
|---|---|
| timestamp | Time of the step in milliseconds since reset |
| from, to | Setpoint before and after the step, millivolts |
| sample_period | Time between two samples in nanoseconds (160000 with the default configuration) |
| count | Number of SAMPLE lines (256 unless the timeout of 200 ms expired) |
| index, value | Sample number from 0 and average value in millivolts |

The control loop keeps running during the capture; TELEMETRY pauses until `CAPTURE_END`.

### 2.6 RECORD

Reply to the `RECORD` command: 8000 consecutive raw samples of one ADC channel, written to memory by the DMA of the IP.

```
RECORD,<timestamp>,<channel>,<sample_period>,<count>,<lost>
RAW,<index>,<samples>
...
RECORD_END
```

| Field | Meaning |
|---|---|
| timestamp | Start of the recording in milliseconds since reset |
| channel | ADC channel, 0 to 7 |
| sample_period | Time between two samples of this channel in nanoseconds (12000) |
| count | Number of samples (8000, a window of 96 ms) |
| lost | Samples dropped by the DMA during the recording |
| index | Number of the first sample in the line |
| samples | 16 samples, each written as 3 hexadecimal digits, in millivolts |

Channel 0 is still sampled during the recording, so the control loop keeps running. TELEMETRY pauses until `RECORD_END`.

### 2.7 BENCHMARK

Reply to the `BENCHMARK` command: the same ADC stream is stored in three ways for at least 50 ms each, one line per method.

```
BENCHMARK,<method>,<sample_divider>,<expected>,<received>,<load>,<missed>
```

| Field | Meaning |
|---|---|
| method | `CPU` (one interrupt per sample), `FIFO` (one interrupt per 128 samples) or `DMA` |
| sample_divider | Clock cycles between two samples (500 gives 100,000 samples per second) |
| expected | Samples converted by the ADC, calculated from the elapsed time (accuracy 1 sample) |
| received | Samples stored in memory |
| load | Processor time used for sampling, per mille, compared with a run without sampling |
| missed | Periods of the 1 ms control interrupt that were missed |

### 2.8 STREAM

Reply to the `STREAM` command. The DMA writes one half of the sample memory while the processor analyzes the other half, so recording never stops.

```
STREAM,<timestamp>,<channel>,<sample_period>,<block_samples>
BLOCK,<index>,<minimum>,<maximum>,<mean>,<crossings>,<position>,<busy>
...
STREAM_END,<blocks>,<overruns>,<lost>
```

| Field | Meaning |
|---|---|
| sample_period | Time between two samples of this channel in nanoseconds (12000) |
| block_samples | Samples of this channel in one half (4096, 49 ms) |
| minimum, maximum, mean | Voltage in this block, millivolts |
| crossings | Rising crossings of the middle level since the start |
| position | Sample number of the latest rising crossing since the start |
| busy | Processor time used for this block in microseconds |
| overruns | Blocks that the DMA started to overwrite before the processor finished |
| lost | Samples dropped by the DMA |

The signal frequency is the difference of `crossings` divided by the difference of `position` times `sample_period`. The control loop and the hardware fail-safe keep running; TELEMETRY and FAULT lines pause until `STREAM_END`. Any new command ends the stream early.

### 2.9 REACTION

Reply to the `REACTION` command: the processor reaction time of repeated faults, from FAULT_TIME (latched by the IP) to the entry of the interrupt service routine.

```
REACTION,<timestamp>,<state>,<count>
TIME,<index>,<nanoseconds>
...
REACTION_END
```

Each fault is raised by the threshold comparator at a time that is not synchronized with the processor, so the results include faults that arrive while the control interrupt is running. In `RUN` the output voltage drops during the measurement and recovers afterwards.

## 3. Commands from the PC

| Command | Arguments | Range | Effect |
|---|---|---|---|
| `SET,<setpoint>` | millivolts | 300 to 3000 | Change the setpoint |
| `GAIN,<proportional>,<integral>` | gains multiplied by 1000 | 0 to 100000 each | Change the PI gains |
| `THRESHOLD,<high>,<low>` | millivolts | 0 to 4095, low < high; low = 0 disables the low threshold | Change the fault thresholds |
| `RUN` | none | | Start the control loop (state `STOP` to `RUN`) |
| `STOP` | none | | Stop the control loop and set the duty to 0 (state `RUN` to `STOP`) |
| `CLEAR` | none | | Clear a fault (state `FAULT` to `STOP`) |
| `RATE,<rate>` | messages per second | 1 to 50 | Change the TELEMETRY rate |
| `STATUS` | none | | Send one TELEMETRY line immediately |
| `CAPTURE,<setpoint>` | millivolts | 300 to 3000; only in RUN | Apply a setpoint step and reply with a CAPTURE block |
| `RECORD,<channel>` | ADC channel | 0 to 7 | Record 8000 raw samples by DMA and reply with a RECORD block |
| `BENCHMARK,<sample_divider>` | clock cycles | 300 to 5000; not in RUN | Compare CPU, FIFO and DMA sampling and reply with three BENCHMARK lines |
| `STREAM,<channel>,<seconds>` | ADC channel, seconds | 0 to 7, 1 to 60 | Process samples continuously with two alternating buffers and reply with a STREAM block |
| `REACTION,<count>` | number of faults | 1 to 1000; not in FAULT | Measure the processor reaction time on repeated threshold faults and reply with a REACTION block |

Default thresholds after reset: high 3200 mV, low disabled. The `THRESHOLD` command overrides them.

## 4. States

```
         RUN                fault
 STOP ─────────► RUN ─────────────────► FAULT
  ▲  ◄─────────   │                       │
  │     STOP      │ fault                 │
  │               ▼                       │
  └──────────── FAULT ◄───────────────────┘
       CLEAR
```

- A fault can occur in any state (a software fault or a threshold crossing).
- In `FAULT` the hardware fail-safe keeps all PWM outputs low; only `CLEAR` (or KEY3 on the board) leaves this state.
- After `CLEAR` the system is in `STOP`; the user starts it again with `RUN`, so the output never restarts on its own.

## 5. Example Session

`>` lines are sent by the PC, `<` lines by the firmware.

```
< INFO,AEGIS,0.2.0,AE015001
< TELEMETRY,1000,1500,0,0,STOP,NONE
> SET,1650
< OK,SET
> RUN
< OK,RUN
< TELEMETRY,1050,1650,412,250,RUN,NONE
< TELEMETRY,1100,1650,1580,520,RUN,NONE
< TELEMETRY,1150,1650,1648,500,RUN,NONE
> GAIN,800,50
< OK,GAIN
> SET,5000
< ERROR,OUT_OF_RANGE,SET
> JUMP
< ERROR,UNKNOWN_COMMAND,JUMP
> THRESHOLD,2000,0
< OK,THRESHOLD
> SET,2500
< OK,SET
< TELEMETRY,1400,2500,1990,780,RUN,NONE
< FAULT,1412,HIGH,2013
< TELEMETRY,1450,2500,35,0,FAULT,HIGH
> RUN
< ERROR,NOT_ALLOWED,RUN
> CLEAR
< OK,CLEAR
< TELEMETRY,1500,2500,12,0,STOP,NONE
```

## 6. Implementation Notes

- Firmware: commands are read without blocking; one line is buffered until `\n`; TELEMETRY is sent from the main loop, never from an interrupt service routine.
- PC application: lines that do not start with a known message type (for example text printed by `nios2-terminal` itself) are ignored.
- Bandwidth: one TELEMETRY line is about 40 characters; 20 lines per second need about 800 bytes per second, well below the JTAG UART capacity.

## 7. Revision History

| Version | Date | Change |
|---|---|---|
| 1.0 | 2026-12-07 | First version |
| 1.1 | 2026-12-07 | Default thresholds documented (high 3200 mV, low disabled) |
| 1.2 | 2026-12-07 | CAPTURE command for high-resolution step capture from the IP FIFO |
| 1.3 | 2026-12-28 | RECORD, BENCHMARK, STREAM and REACTION commands, TIMEOUT error code |