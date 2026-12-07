\# PC Application



Python tools for the AEGIS board, using the serial protocol in `docs/serial\_protocol.md` over the JTAG UART.



| File | Purpose |

|---|---|

| `aegis\_monitor.py` | Monitoring application: real-time plot of setpoint, measured value and duty; buttons for every protocol command; CSV logging; replay of recorded sessions |

| `telemetry\_logger.py` | Command-line measurement tool: step response scenario (TELEMETRY, 20 ms) and FIFO capture (160 us); rise time, overshoot, settling time, steady-state error |

| `sample\_monitor\_session.txt` | Simulated session (host simulation, not measured) for the offline mode |

| `sample\_session.txt`, `sample\_capture\_session.txt` | Small samples for testing `telemetry\_logger.py` |



\## Installation



1\. Python 3.8 or newer (Windows: tick "Add Python to PATH" during installation).

2\. `python -m pip install matplotlib` (only needed for `aegis\_monitor.py`).

3\. Quartus Prime Lite 18.1 with the Nios II tools (`nios2-terminal`).



\## Use



\- Board connected and FPGA programmed: close the Eclipse console and `nios2-terminal`, then run `python aegis\_monitor.py` and click \*\*Connect to board\*\*.

\- Without a board: `python aegis\_monitor.py --replay sample\_monitor\_session.txt`.

\- Another `nios2-terminal` location: `python aegis\_monitor.py --terminal <path>`.

\- Only one program can use the JTAG UART at a time.

