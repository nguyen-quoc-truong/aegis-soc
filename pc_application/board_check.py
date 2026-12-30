import argparse #Doc tham so dong lenh
import csv #Ghi file CSV
import os #Tao thu muc ket qua
import queue #Hang doi cac dong nhan tu board
import time #Do thoi gian cho

import numpy #Tinh pho tan so

from aegis_monitor import DEFAULT_TERMINAL, TerminalConnection #Dung chung ket noi voi ung dung
from telemetry_logger import analyze_steps, capture_to_rows, parse_telemetry #Dung chung cach phan tich

SETPOINTS = [500, 1000, 1650, 2500, 3000] #Cac diem dat can do, mV
MODE_NAMES = ["software", "hardware"] #MODE,0 va MODE,1
SETTLE_SECONDS = 0.5 #Cho dien ap on dinh sau khi doi diem dat
MEASURE_SECONDS = 2 #Thoi gian lay trung binh o moi diem dat
STEADY_ERROR_MAXIMUM = 15 #Sai so trung binh cho phep, mV
DIVIDERS = [300, 500, 1000, 2000, 5000] #Cac chu ky lay mau de so sanh CPU, FIFO, DMA
BENCHMARK_REPEATS = 3 #So lan do o moi chu ky
REACTION_COUNT = 1000 #So lan tao loi
SOURCE_ERROR_MAXIMUM = 0.02 #Tan so do duoc sai toi da 2 phan tram
SOURCE_AMPLITUDE_MINIMUM = 50 #Nho hon muc nay coi nhu chua noi nguon, mV
SPECTRUM_DIFFERENCE_MAXIMUM = 5 #Mach FFT va CPU chenh nhau toi da, mV
TONE_MINIMUM = 200 #Khoang tan so ma lenh TONE cho phep, Hz
TONE_MAXIMUM = 6000
HANG_SECONDS = 10 #Thoi gian treo CPU de kip noi dien tro
HANG_SETPOINT = 1000 #Diem dat luc thu treo CPU, mV
HANG_ERROR_MAXIMUM = 50 #PI phan cung phai giu sai so trong khoang nay, mV
MOTOR_DUTY = 300 #Duty thu dong co, phan nghin
MOTOR_CURRENT_LIMIT = 1000 #Gioi han dong luc chay thu, mA
LOST_CURRENT_MINIMUM = 10 #Nguong mat dong nho hon muc nay thi khong tin duoc, mA
BUTTON_HANG_SECONDS = 6 #Thoi gian treo CPU de thu nut nhan
CLAP_RATIO_MINIMUM = 4 #Tieng vo tay phai lon hon tieng on it nhat 4 lan
REPLY_TIMEOUT = 5 #Cho tra loi cua 1 lenh ngan, giay
BLOCK_TIMEOUT = 90 #Cho 1 khoi du lieu dai, giay
MANUAL_TIMEOUT = 30 #Cho nguoi lam thao tac bang tay, giay


class CheckError(Exception): #Mot phep kiem tra khong dat
    pass


class Board: #Gui lenh va nhan tra loi, luu lai moi dong
    def __init__(self, terminal_path, log_path):
        self.lines = queue.Queue() #Cac dong nhan duoc
        self.log = open(log_path, "w") #Luu nguyen van de phan tich lai khi can
        self.connection = TerminalConnection(terminal_path, self.lines)
        self.has_history = False #True khi firmware co lenh HISTORY (tu 0.5.0)
        self.has_spectrum = False #True khi firmware co lenh SPECTRUM (tu 0.6.0)
        self.has_loss_detection = False #True khi firmware co lenh ADC (tu 0.7.0)
        self.has_motor_button = False #True khi firmware co lenh CLAP va OPEN (tu 0.8.0)

    def read(self, deadline): #Lay 1 dong, tra ve None khi het gio
        try:
            line = self.lines.get(timeout=max(0.01, deadline - time.monotonic()))
        except queue.Empty:
            return None
        if line is None: #nios2-terminal da dong
            raise ConnectionError("nios2-terminal closed the connection")
        self.log.write(line + "\n")
        return line

    def send(self, command):
        self.log.write("> " + command + "\n")
        self.connection.send(command)

    def collect(self, command, end, timeout): #Gui lenh, gom cac dong cho toi khi gap dong bat dau bang end
        name = command.split(",")[0]
        self.send(command)
        deadline = time.monotonic() + timeout
        received = []
        while True:
            line = self.read(deadline)
            if line is None:
                raise CheckError(f"no reply to {command}")
            if line.startswith("ERROR,") and line.endswith("," + name):
                raise CheckError(line)
            received.append(line)
            if line.startswith(end):
                return received

    def request(self, command): #Lenh chi tra loi OK
        self.collect(command, "OK," + command.split(",")[0], REPLY_TIMEOUT)

    def telemetry(self, seconds): #Gom TELEMETRY trong so giay cho truoc, tinh theo dong ho cua board
        deadline = time.monotonic() + seconds + REPLY_TIMEOUT
        rows = []
        while not rows or rows[-1]["timestamp"] - rows[0]["timestamp"] < seconds * 1000:
            line = self.read(deadline)
            if line is None:
                raise CheckError("telemetry stopped")
            row = parse_telemetry(line)
            if row is not None:
                rows.append(row)
        return rows

    def wait_fault(self, source, timeout): #Cho dong FAULT cua 1 nguon loi
        deadline = time.monotonic() + timeout
        while True:
            line = self.read(deadline)
            if line is None:
                raise CheckError(f"no {source} fault in {timeout} s")
            fields = line.split(",")
            if fields[0] == "FAULT" and len(fields) == 4:
                if fields[2] != source:
                    raise CheckError(f"expected {source} fault, received {line}")
                return line

    def wait_line(self, start, timeout): #Cho 1 dong bat dau bang start
        deadline = time.monotonic() + timeout
        while True:
            line = self.read(deadline)
            if line is None:
                raise CheckError(f"no {start} line in {timeout} s")
            if line.startswith(start):
                return line

    def prepare(self, mode=0): #Dua he thong ve trang thai biet truoc
        if self.has_history: #Dang ghi vao SDRAM thi MONITOR,0 bi tu choi
            self.request("HISTORY,0")
        if self.has_loss_detection: #Phep kiem tra truoc co the da tat ADC
            self.request("ADC,1")
        if self.has_motor_button: #Khong kiem tra mat dong trong cac phep khac
            self.request("OPEN,0")
        for command in ("STOP", "MONITOR,0", "FILTER,0", "TONE,1000,0", f"CURRENT,{MOTOR_CURRENT_LIMIT}", "THRESHOLD,3200,0", "CLEAR", "GAIN,300,30", "RATE,20", f"MODE,{mode}"): #Bo nguyen nhan gay loi truoc roi moi CLEAR
            self.request(command)

    def close(self): #Luon tat dong co va vong dieu khien truoc khi thoat
        try:
            self.send("STOP")
            time.sleep(0.5)
        finally:
            self.connection.close()
            self.log.close()


class Checker: #Chay tung phep kiem tra va ghi ket qua
    def __init__(self, board, folder, arguments):
        self.board = board
        self.folder = folder
        self.arguments = arguments
        self.results = [] #Cac dong cua bang tong ket

    def save(self, name, header, rows): #Ghi 1 file CSV
        with open(os.path.join(self.folder, name), "w", newline="") as output_file:
            writer = csv.writer(output_file)
            writer.writerow(header)
            writer.writerows(rows)

    def run(self, name, check): #Chay 1 phep kiem tra, loi thi ghi lai roi lam tiep phep sau
        print(f"\n{name} ...")
        try:
            result, detail = "PASS", check()
        except CheckError as error:
            result, detail = "FAIL", str(error)
        print(f"{result}: {detail}")
        self.results.append((result, name, detail))

    def finish(self): #In va luu bang tong ket
        lines = [f"{result}  {name}: {detail}" for result, name, detail in self.results]
        passed = sum(result == "PASS" for result, name, detail in self.results)
        lines.append(f"{passed} PASS, {len(self.results) - passed} FAIL")
        with open(os.path.join(self.folder, "summary.txt"), "w") as summary_file:
            summary_file.write("\n".join(lines) + "\n")
        print("\n" + "\n".join(lines))
        print("Results saved to " + os.path.abspath(self.folder))

    def check_firmware(self): #Lenh MODE chi co tu firmware 0.4.0
        self.board.request("STOP")
        try:
            self.board.prepare()
        except CheckError as error:
            raise CheckError(f"{error} (program aegis_top_v3.sof and aegis_app_v3.elf, or a newer pair)")
        try:
            self.board.request("HISTORY,0")
            self.board.has_history = True
        except CheckError: #Firmware 0.4.0 khong co SDRAM, van kiem tra cac phan khac
            return "firmware 0.4.0, no SDRAM recording"
        try:
            self.board.collect("SPECTRUM,0,0", "SPECTRUM_END", BLOCK_TIMEOUT)
            self.board.has_spectrum = True
        except CheckError: #Firmware 0.5.0 khong co mach FFT
            return "firmware 0.5.0, no hardware spectrum"
        try:
            self.board.request("ADC,1")
            self.board.has_loss_detection = True
        except CheckError: #Firmware 0.6.0 chi phat hien dut day khi dung PI phan cung
            return "firmware 0.6.0, no ADC loss detection"
        try:
            self.board.request("OPEN,0")
            self.board.has_motor_button = True
        except CheckError: #Firmware 0.7.0 chua co nut nhan, vo tay va mat dong
            return "firmware 0.7.0, no motor button"
        return "firmware 0.8.0 or newer, every feature available"

    def check_steady_state(self): #Sai so xac lap cua 2 bo dieu khien
        rows = []
        worst = 0
        for mode, mode_name in enumerate(MODE_NAMES):
            self.board.prepare(mode)
            self.board.request("SET,500")
            self.board.request("RUN")
            for setpoint in SETPOINTS:
                self.board.request(f"SET,{setpoint}")
                self.board.telemetry(SETTLE_SECONDS)
                samples = self.board.telemetry(MEASURE_SECONDS)
                if any(row["state"] != "RUN" for row in samples):
                    raise CheckError(f"{mode_name} control stopped at {setpoint} mV, fault source {samples[-1]['fault_source']}")
                measured = [row["measured"] for row in samples]
                mean = sum(measured) / len(measured)
                worst = max(worst, abs(mean - setpoint))
                rows.append([mode_name, setpoint, f"{mean:.1f}", min(measured), max(measured), samples[-1]["duty"], len(measured)])
                print("  {} control, setpoint {} mV: mean {} mV, minimum {}, maximum {}".format(*rows[-1][:5]))
        self.save("steady_state.csv", ["control", "setpoint_millivolts", "mean", "minimum", "maximum", "duty_per_mille", "samples"], rows)
        if worst > STEADY_ERROR_MAXIMUM:
            raise CheckError(f"largest mean error {worst:.1f} mV")
        return f"largest mean error {worst:.1f} mV"

    def check_step_response(self): #Dap ung buoc 1000 len 2000 mV
        rows = []
        details = []
        for mode, mode_name in enumerate(MODE_NAMES):
            self.board.prepare(mode)
            self.board.request("SET,1000")
            self.board.request("RUN")
            self.board.telemetry(1)
            lines = self.board.collect("CAPTURE,2000", "CAPTURE_END", BLOCK_TIMEOUT)
            header = next(line for line in lines if line.startswith("CAPTURE,")).split(",")
            samples = [int(line.split(",")[2]) for line in lines if line.startswith("SAMPLE,")]
            period = int(header[4])
            if len(samples) != int(header[5]) or not samples:
                raise CheckError(f"{len(samples)} of {header[5]} samples received")
            rows += [[mode_name, index * period / 1000, value] for index, value in enumerate(samples)]
            step = analyze_steps(capture_to_rows({"from": int(header[2]), "to": int(header[3]), "period": period, "samples": samples}))[0]
            details.append(f"{mode_name}: rise {step['rise_time'] / 1000:.1f} ms, overshoot {step['overshoot']:.1f} %")
        self.save("step_response.csv", ["control", "time_microseconds", "millivolts"], rows)
        return "; ".join(details)

    def record(self, command, name): #Lenh RECORD hoac REPLAY, tra ve mang mau (mV) va tan so lay mau (Hz)
        lines = self.board.collect(command, "RECORD_END", BLOCK_TIMEOUT)
        header = next(line for line in lines if line.startswith("RECORD,")).split(",")
        text = "".join(line.split(",")[2] for line in lines if line.startswith("RAW,"))
        samples = numpy.array([int(text[position:position + 3], 16) for position in range(0, len(text), 3)])
        period = int(header[3])
        if len(samples) != int(header[4]):
            raise CheckError(f"{len(samples)} of {header[4]} samples received")
        if int(header[5]) != 0:
            raise CheckError(f"{header[5]} samples lost")
        self.save(name, ["time_microseconds", "millivolts"], [[index * period / 1000, value] for index, value in enumerate(samples)])
        return samples, 1e9 / period

    def check_record(self):
        self.board.prepare()
        self.board.request("SET,1650")
        self.board.request("RUN")
        self.board.telemetry(1)
        samples, rate = self.record("RECORD,0", "record_channel_0.csv")
        return f"{len(samples)} samples, 0 lost, mean {samples.mean():.0f} mV, standard deviation {samples.std():.1f} mV"

    def check_benchmark(self): #CPU, FIFO va DMA o nhieu toc do lay mau
        self.board.prepare()
        rows = []
        for divider in DIVIDERS:
            for repeat in range(BENCHMARK_REPEATS):
                lines = self.board.collect(f"BENCHMARK,{divider}", "BENCHMARK,DMA", REPLY_TIMEOUT)
                rows += [[repeat + 1] + line.split(",")[1:] for line in lines if line.startswith("BENCHMARK,")]
            for row in rows[-3:]: #Lan do cuoi cung
                print(f"  {50000000 // divider} samples/s, {row[1]}: received {row[4]} of {row[3]}, load {int(row[5]) / 10:.1f} %")
        self.save("benchmark.csv", ["repeat", "method", "divider", "expected", "received", "load_per_mille", "missed_control_periods"], rows)
        lost = [row for row in rows if row[1] == "DMA" and int(row[4]) < int(row[3])]
        if lost:
            raise CheckError(f"DMA lost samples at divider {lost[0][2]}")
        return "DMA received every sample at every rate"

    def stream(self, channel, name): #STREAM lien tuc, tra ve cac dong BLOCK
        seconds = self.arguments.stream_seconds
        lines = self.board.collect(f"STREAM,{channel},{seconds}", "STREAM_END", seconds + BLOCK_TIMEOUT)
        rows = [line.split(",")[1:] for line in lines if line.startswith("BLOCK,")]
        blocks, overruns, lost = lines[-1].split(",")[1:4]
        self.save(name, ["block", "minimum", "maximum", "mean", "crossings", "last_crossing", "processing_microseconds"], rows)
        if int(overruns) != 0 or int(lost) != 0 or len(rows) != int(blocks):
            raise CheckError(f"{overruns} overruns, {lost} samples lost, {len(rows)} of {blocks} blocks received")
        return f"{seconds} s, {blocks} blocks of 4096 samples, 0 overruns, 0 lost"

    def check_stream(self):
        self.board.prepare()
        self.board.request("RUN")
        return self.stream(0, "stream_channel_0.csv")

    def check_reaction(self): #Thoi gian phan ung cua CPU, luc dung va luc dang dieu khien
        details = []
        for state in ("STOP", "RUN"):
            self.board.prepare()
            if state == "RUN":
                self.board.request("RUN")
                self.board.telemetry(1)
            lines = self.board.collect(f"REACTION,{REACTION_COUNT}", "REACTION_END", BLOCK_TIMEOUT)
            times = [int(line.split(",")[2]) for line in lines if line.startswith("TIME,")]
            self.save(f"reaction_{state.lower()}.csv", ["index", "reaction_nanoseconds"], enumerate(times))
            if len(times) != REACTION_COUNT:
                raise CheckError(f"{len(times)} of {REACTION_COUNT} results received")
            details.append(f"{state}: mean {sum(times) / len(times) / 1000:.2f} us, maximum {max(times) / 1000:.2f} us")
        return "; ".join(details)

    def check_threshold(self): #Vuot nguong tren thi phan cung cat PWM, bo loi thi chay lai duoc
        self.board.prepare()
        self.board.request("SET,1650")
        self.board.request("RUN")
        self.board.telemetry(1)
        self.board.send("THRESHOLD,1500,0") #FAULT co the den truoc OK nen khong cho OK
        fault = self.board.wait_fault("HIGH", REPLY_TIMEOUT)
        self.board.prepare()
        self.board.request("RUN")
        self.board.telemetry(1)
        return fault

    def check_memory(self): #Thu SDRAM
        line = self.board.collect("MEMORY", "MEMORY,", BLOCK_TIMEOUT)[-1]
        kilobytes, tested, errors = (int(value) for value in line.split(",")[1:4])
        detail = f"{kilobytes // 1024} MB, {tested} words tested, {errors} errors"
        if errors != 0:
            raise CheckError(detail)
        return detail

    def check_history(self): #Ghi dai vao SDRAM, tao loi, xem lai luc xay ra loi
        seconds = self.arguments.history_seconds
        self.board.prepare()
        self.board.request("SET,1650")
        self.board.request("MONITOR,1")
        self.board.request("RUN")
        self.board.telemetry(1)
        self.board.request("HISTORY,1")
        print(f"  Recording 3 channels for {seconds} s")
        self.board.telemetry(seconds)
        self.board.send("THRESHOLD,1500,0") #Loi thi firmware ghi them 1 giay roi tu dung
        self.board.wait_fault("HIGH", REPLY_TIMEOUT)
        line = self.board.wait_line("HISTORY_END,", REPLY_TIMEOUT)
        duration, fault_offset, lost = (int(value) for value in line.split(",")[1:4])
        if lost != 0 or fault_offset == 0:
            raise CheckError(line)
        samples, rate = self.record(f"REPLAY,0,{fault_offset + 100},1", "history_voltage_at_fault.csv") #Bat dau 100 ms truoc loi
        self.record(f"REPLAY,1,{fault_offset + 50},1", "history_microphone_at_fault.csv")
        before = samples[:int(0.09 * rate)].mean() #90 ms dau, truoc loi
        after = samples[-int(0.02 * rate):].mean() #20 ms cuoi, sau loi
        detail = f"{duration / 1000:.1f} s kept, 0 lost, {before:.0f} mV before the fault, {after:.0f} mV after"
        if abs(before - 1650) > 50 or after > 300:
            raise CheckError(detail)
        self.board.prepare()
        return detail

    def hardware_spectrum(self, channel, compare, name): #SPECTRUM 1 kenh, tra ve cac truong tieu de va bien do (mV)
        lines = self.board.collect(f"SPECTRUM,{channel},{compare}", "SPECTRUM_END", BLOCK_TIMEOUT)
        header = [int(value) for value in next(line for line in lines if line.startswith("SPECTRUM,")).split(",")[1:]]
        text = "".join(line.split(",")[2] for line in lines if line.startswith("BIN,"))
        amplitudes = numpy.array([int(text[position:position + 4], 16) / 16 for position in range(0, len(text), 4)])
        if len(amplitudes) != header[3]:
            raise CheckError(f"{len(amplitudes)} of {header[3]} amplitudes received")
        self.save(name, ["frequency_hertz", "amplitude_millivolts"], [[index * header[2] / 1000, value] for index, value in enumerate(amplitudes)])
        return header, amplitudes

    def check_spectrum(self): #Mach FFT va CPU phai cho cung ket qua, do luon toc do
        self.board.prepare()
        self.board.request("SET,1650")
        self.board.request("RUN")
        self.board.telemetry(1)
        header, amplitudes = self.hardware_spectrum(0, 1, "spectrum_channel_0.csv")
        hardware, total, software, difference = header[4:8]
        detail = f"hardware {hardware / 1e6:.3f} ms, {total / 1e6:.2f} ms with data copy, processor {software / 1e6:.1f} ms, largest difference {difference} mV"
        if difference > SPECTRUM_DIFFERENCE_MAXIMUM:
            raise CheckError(detail)
        return detail

    def check_source_spectrum(self): #Pho phan cung cua nguon that
        self.board.prepare()
        header, amplitudes = self.hardware_spectrum(1, 1, "spectrum_source.csv")
        peak = int(numpy.argmax(amplitudes[2:])) + 2 #Bo vung gan 0 Hz
        frequency = peak * header[2] / 1000
        detail = f"peak at {frequency:.0f} Hz, {amplitudes[peak]:.0f} mV, difference from the processor {header[7]} mV"
        if abs(frequency - self.arguments.source) > 1.5 * header[2] / 1000 or header[7] > SPECTRUM_DIFFERENCE_MAXIMUM:
            raise CheckError(detail)
        return detail

    def spectrum_peak(self, samples, rate): #Tan so va bien do cua thanh phan lon nhat
        window = numpy.hanning(len(samples))
        spectrum = numpy.abs(numpy.fft.rfft((samples - samples.mean()) * window)) * 2 / window.sum()
        index = int(numpy.argmax(spectrum[3:])) + 3 #Bo vung gan 0 Hz
        return index * rate / len(samples), spectrum[index]

    def check_source(self): #Nguon that vao ADC_IN1: dung tan so, bo loc dung nhu thiet ke
        self.board.prepare()
        samples, rate = self.record("RECORD,1", "source_raw.csv")
        frequency, amplitude = self.spectrum_peak(samples, rate)
        if amplitude < SOURCE_AMPLITUDE_MINIMUM:
            raise CheckError(f"amplitude only {amplitude:.0f} mV, check the wire to ADC_IN1")
        if abs(frequency - self.arguments.source) > max(SOURCE_ERROR_MAXIMUM * self.arguments.source, 2 * rate / len(samples)):
            raise CheckError(f"measured {frequency:.0f} Hz instead of {self.arguments.source} Hz")
        self.board.request("FILTER,1")
        filtered, rate = self.record("RECORD,1", "source_filtered.csv")
        self.board.request("FILTER,0")
        position = int(round(frequency * len(filtered) / rate))
        window = numpy.hanning(len(filtered))
        spectrum = numpy.abs(numpy.fft.rfft((filtered - filtered.mean()) * window)) * 2 / window.sum()
        ratio = spectrum[max(0, position - 2):position + 3].max() / amplitude #Phan con lai sau bo loc
        detail = f"{frequency:.0f} Hz, amplitude {amplitude:.0f} mV, filter passes {ratio * 100:.1f} %"
        if (frequency <= 2000 and ratio < 0.9) or (frequency >= 8000 and ratio > 0.1): #Bo loc giu duoi 2 kHz, chan tu 8 kHz
            raise CheckError(detail)
        self.amplitude = amplitude #De chon nguong cho check_tone
        return detail

    def check_source_stream(self):
        self.board.prepare()
        return self.stream(1, "stream_channel_1.csv")

    def check_tone(self): #Chi dung tan so moi bao loi
        frequency = self.arguments.source
        threshold = min(2000, int(self.amplitude * 0.6))
        other = frequency * 3 // 2 if frequency <= 4000 else frequency * 2 // 3 #Tan so khac, khong duoc bao loi
        self.board.prepare()
        self.board.request(f"TONE,{other},{threshold}")
        self.board.request("MONITOR,1")
        if any(row["state"] == "FAULT" for row in self.board.telemetry(1)):
            raise CheckError(f"false alarm when looking for {other} Hz")
        self.board.send(f"TONE,{frequency},{threshold}")
        fault = self.board.wait_fault("TONE", REPLY_TIMEOUT)
        self.board.prepare()
        return f"{other} Hz ignored, {frequency} Hz detected ({fault})"

    def check_processor_hang(self): #Noi tai trong luc CPU treo: chi PI phan cung giu duoc dien ap
        values = []
        for mode, mode_name in enumerate(MODE_NAMES):
            self.board.prepare(mode)
            self.board.request(f"SET,{HANG_SETPOINT}")
            self.board.request("RUN")
            self.board.telemetry(1)
            input(f"  {mode_name} control: take the 10 kOhm resistor, disconnected, then press Enter")
            self.board.request(f"HANG,{HANG_SECONDS}")
            print(f"  Processor stopped for {HANG_SECONDS} s: connect the resistor from ADC_IN0 to GND NOW and keep it there")
            deadline = time.monotonic() + HANG_SECONDS + REPLY_TIMEOUT
            row = None
            while row is None: #Dong dau tien sau khi CPU song lai la dien ap luc dang treo
                line = self.board.read(deadline)
                if line is None:
                    raise CheckError("no telemetry after the hang")
                row = parse_telemetry(line)
            values.append(row["measured"])
            print(f"  {row['measured']} mV at the end of the hang")
            input("  Disconnect the resistor, then press Enter")
        self.board.prepare()
        detail = f"setpoint {HANG_SETPOINT} mV, software control {values[0]} mV, hardware control {values[1]} mV"
        if abs(values[1] - HANG_SETPOINT) > HANG_ERROR_MAXIMUM or values[0] > HANG_SETPOINT - 2 * HANG_ERROR_MAXIMUM:
            raise CheckError(detail)
        return detail

    def check_adc_silence(self): #ADC ngung tra ket qua thi phai cat PWM voi ca 2 bo dieu khien
        details = []
        for mode, mode_name in enumerate(MODE_NAMES):
            self.board.prepare(mode)
            self.board.request(f"SET,{HANG_SETPOINT}")
            self.board.request("RUN")
            self.board.telemetry(1)
            self.board.request("ADC,0")
            fault = self.board.wait_fault("ADC", REPLY_TIMEOUT)
            if self.board.telemetry(0.5)[-1]["duty"] != 0:
                raise CheckError(f"{mode_name} control: duty is not 0 after {fault}")
            self.board.request("ADC,1")
            self.board.request("CLEAR")
            self.board.request("RUN")
            measured = self.board.telemetry(1)[-1]["measured"] #ADC chay lai thi dieu khien lai duoc
            if abs(measured - HANG_SETPOINT) > HANG_ERROR_MAXIMUM:
                raise CheckError(f"{mode_name} control: {measured} mV after ADC started again")
            details.append(f"{mode_name} control {fault}")
        self.board.prepare()
        return "; ".join(details)

    def check_broken_wire(self): #Dut day ADC_IN0
        details = []
        for mode, mode_name in enumerate(MODE_NAMES):
            if mode == 0 and not self.board.has_loss_detection: #Firmware cu: PI phan mem khong phat hien duoc
                continue
            self.board.prepare(mode)
            self.board.request(f"SET,{HANG_SETPOINT}")
            self.board.request("RUN")
            self.board.telemetry(1)
            print(f"  {mode_name} control: pull the ADC_IN0 wire out of the RC circuit NOW, keep the pull-down resistor on ADC_IN0")
            fault = self.board.wait_fault("CONTROL", MANUAL_TIMEOUT)
            input("  Connect the wire again, then press Enter")
            details.append(f"{mode_name} control {fault}")
        self.board.prepare()
        return "; ".join(details)

    def monitor_values(self, position, seconds): #1 cot cua cac dong MONITOR: 2 duty dong co, 3 dong dien mA, 4 bien do am mV
        deadline = time.monotonic() + seconds + REPLY_TIMEOUT
        first = None
        values = []
        while True:
            line = self.board.read(deadline)
            if line is None:
                raise CheckError("MONITOR lines stopped")
            fields = line.split(",")
            if fields[0] == "FAULT":
                raise CheckError(line)
            if fields[0] == "MONITOR" and len(fields) == 5:
                timestamp = int(fields[1])
                first = timestamp if first is None else first
                values.append(int(fields[position]))
                if timestamp - first >= seconds * 1000:
                    return values

    def motor_currents(self, seconds): #Dong dien dong co, mA
        return self.monitor_values(3, seconds)

    def wait_motor(self, running): #Cho dong co chay hoac dung, doc tu dong MONITOR
        deadline = time.monotonic() + MANUAL_TIMEOUT
        while True:
            line = self.board.read(deadline)
            if line is None:
                raise CheckError(f"the motor did not {'start' if running else 'stop'} in {MANUAL_TIMEOUT} s, check the button wire on GPIO_6")
            fields = line.split(",")
            if fields[0] == "FAULT":
                raise CheckError(line)
            if fields[0] == "MONITOR" and len(fields) == 5 and (int(fields[2]) > 0) == running:
                return

    def check_motor(self): #Dong co chay, do duoc dong, ket truc thi phan cung cat
        self.board.prepare()
        samples, rate = self.record("RECORD,2", "current_sensor_zero.csv")
        if not 2000 <= samples.mean() <= 3000:
            raise CheckError(f"current sensor reads {samples.mean():.0f} mV, expected about 2500 mV")
        input("  Keep hands and wires away from the motor, turn on the motor supply, then press Enter")
        self.board.request(f"CURRENT,{MOTOR_CURRENT_LIMIT}")
        self.board.request("MONITOR,1")
        self.board.request(f"MOTOR,{MOTOR_DUTY}")
        self.motor_currents(1) #Cho khoi dong mem xong
        currents = self.motor_currents(2)
        running = sum(currents) / len(currents)
        if running < 10:
            raise CheckError("motor current is 0 mA: if the motor turns, swap IP+ and IP- of the ACS712")
        limit = max(200, int(3 * running))
        self.board.request(f"CURRENT,{limit}")
        print(f"  Running current {running:.0f} mA, limit set to {limit} mA. Hold the shaft for 1 to 2 seconds")
        fault = self.board.wait_fault("CURRENT", MANUAL_TIMEOUT)
        self.board.prepare()
        input("  Release the shaft, then press Enter")
        return f"running {running:.0f} mA, limit {limit} mA, {fault}"

    def check_lost_current(self): #Dang cap PWM ma mat dong thi firmware cat
        self.board.prepare()
        self.board.request("MONITOR,1")
        self.board.request(f"MOTOR,{MOTOR_DUTY}")
        self.motor_currents(1) #Cho khoi dong mem xong
        currents = self.motor_currents(2)
        running = sum(currents) / len(currents)
        minimum = int(running / 2)
        if minimum < LOST_CURRENT_MINIMUM:
            raise CheckError(f"running current {running:.0f} mA is too small to tell apart from 0 mA")
        self.board.request(f"OPEN,{minimum}")
        self.motor_currents(3) #Dong co chay binh thuong thi khong duoc bao loi
        print(f"  Running current {running:.0f} mA, minimum set to {minimum} mA. Turn off the motor supply NOW")
        fault = self.board.wait_fault("OPEN", MANUAL_TIMEOUT)
        self.board.prepare()
        input("  Turn on the motor supply again, then press Enter")
        return f"running {running:.0f} mA, minimum {minimum} mA, {fault}"

    def check_motor_button(self): #Nut MKE-M02 bat, tat dong co, va cat duoc ca khi CPU treo
        self.board.prepare()
        print("  Press the MKE-M02 button once to start the motor")
        self.wait_motor(True)
        time.sleep(1)
        print("  Press it again to stop the motor")
        self.wait_motor(False)
        time.sleep(1)
        self.board.request(f"MOTOR,{MOTOR_DUTY}")
        self.wait_motor(True)
        time.sleep(1)
        print(f"  The processor stops for {BUTTON_HANG_SECONDS} s. Press the button NOW and watch the motor")
        self.board.request(f"HANG,{BUTTON_HANG_SECONDS}")
        time.sleep(BUTTON_HANG_SECONDS)
        self.wait_motor(False)
        answer = input("  Did the motor stop at once, while the HEX display was frozen? (y/n) ")
        self.board.prepare()
        if answer.strip().lower() != "y":
            raise CheckError("the motor did not stop while the processor was stopped")
        return "starts, stops, and stops while the processor is stopped"

    def check_clap(self): #Chon nguong theo tieng on that roi thu vo tay
        self.board.prepare()
        self.board.request("CLAP,0")
        self.board.request("MONITOR,1")
        self.board.request(f"MOTOR,{MOTOR_DUTY}")
        print("  The motor is running. Keep quiet for 3 seconds")
        self.monitor_values(4, 1) #Cho muc giua cua micro on dinh
        noise = max(self.monitor_values(4, 3))
        print("  Clap 3 times within 5 seconds, 30 to 50 cm from the microphone")
        clap = max(self.monitor_values(4, 5))
        if clap < CLAP_RATIO_MINIMUM * noise:
            raise CheckError(f"clap {clap} mV, noise {noise} mV: move the microphone away from the motor or turn up its gain")
        threshold = int((clap * noise) ** 0.5) #O giua tieng on va tieng vo tay
        self.board.request(f"CLAP,{threshold}")
        self.monitor_values(4, 3) #Khong vo tay thi khong duoc dung
        print(f"  Noise {noise} mV, clap {clap} mV, threshold set to {threshold} mV. Clap once to stop the motor")
        fault = self.board.wait_fault("CLAP", MANUAL_TIMEOUT)
        self.board.prepare()
        return f"noise {noise} mV, clap {clap} mV, threshold {threshold} mV, {fault}"


def main(): #Chuong trinh chinh
    parser = argparse.ArgumentParser(description="Run every AEGIS board check and save the measurements")
    parser.add_argument("--terminal", default=DEFAULT_TERMINAL, help="path of nios2-terminal")
    parser.add_argument("--stream-seconds", type=int, default=60, help="length of each STREAM test, 1 to 60")
    parser.add_argument("--history-seconds", type=int, default=10, help="length of the SDRAM recording before the fault")
    parser.add_argument("--source", type=int, help="frequency in Hz of the real signal connected to ADC_IN1")
    parser.add_argument("--manual", action="store_true", help="add the processor hang and broken wire checks")
    parser.add_argument("--motor", action="store_true", help="add the motor check")
    parser.add_argument("--button", action="store_true", help="add the MKE-M02 button check")
    parser.add_argument("--clap", action="store_true", help="add the clap check")
    parser.add_argument("--only", action="store_true", help="skip the automatic checks, run only the checks requested above")
    arguments = parser.parse_args()
    folder = os.path.join("results", time.strftime("%Y%m%d_%H%M%S")) #Moi lan chay 1 thu muc rieng
    os.makedirs(folder)
    board = Board(arguments.terminal, os.path.join(folder, "all_lines.txt"))
    checker = Checker(board, folder, arguments)
    try:
        time.sleep(2) #Cho nios2-terminal ket noi voi board
        checker.run("Firmware version", checker.check_firmware)
        if checker.results[0][0] == "PASS":
            if not arguments.only:
                checker.run("Steady state", checker.check_steady_state)
                checker.run("Step response", checker.check_step_response)
                checker.run("DMA record", checker.check_record)
                checker.run("CPU, FIFO and DMA", checker.check_benchmark)
                checker.run("Continuous stream", checker.check_stream)
                checker.run("Processor reaction time", checker.check_reaction)
                checker.run("Threshold protection", checker.check_threshold)
                if board.has_loss_detection:
                    checker.run("ADC stops", checker.check_adc_silence)
                if board.has_spectrum:
                    checker.run("Hardware spectrum", checker.check_spectrum)
                if board.has_history:
                    checker.run("SDRAM", checker.check_memory)
                    checker.run("Long recording", checker.check_history)
            if arguments.source:
                checker.run("Real source", checker.check_source)
                if checker.results[-1][0] == "PASS":
                    checker.run("Continuous stream of the source", checker.check_source_stream)
                    if board.has_spectrum:
                        checker.run("Hardware spectrum of the source", checker.check_source_spectrum)
                    if TONE_MINIMUM <= arguments.source <= TONE_MAXIMUM:
                        checker.run("Tone detector", checker.check_tone)
            if arguments.manual:
                checker.run("Processor hang", checker.check_processor_hang)
                checker.run("Broken wire", checker.check_broken_wire)
            if arguments.motor:
                checker.run("Motor", checker.check_motor)
                if board.has_motor_button and checker.results[-1][0] == "PASS":
                    checker.run("Lost motor current", checker.check_lost_current)
            if arguments.button and board.has_motor_button:
                checker.run("Motor button", checker.check_motor_button)
            if arguments.clap and board.has_motor_button:
                checker.run("Clap", checker.check_clap)
    except (ConnectionError, KeyboardInterrupt) as error:
        checker.results.append(("FAIL", "Session", str(error) or "stopped by the user"))
    finally:
        board.close()
        checker.finish()


if __name__ == "__main__":
    main()
