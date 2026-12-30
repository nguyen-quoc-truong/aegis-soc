import argparse #Doc tham so dong lenh
import csv #Ghi file CSV
import queue #Hang doi giua luong doc du lieu va giao dien
import subprocess #Chay nios2-terminal
import threading #Luong doc du lieu rieng
import time #Giu nhip thoi gian khi phat lai
import tkinter as tk #Thu vien giao dien
from collections import deque #Bo dem vong cho du lieu do thi
from tkinter import filedialog, messagebox, ttk #Hop thoai va cac thanh phan giao dien

import numpy #Tinh pho tan so
from matplotlib.backends.backend_tkagg import FigureCanvasTkAgg, NavigationToolbar2Tk #Nhung do thi Matplotlib vao Tkinter va thanh cong cu phong to, keo do thi
from matplotlib.figure import Figure #Do thi

DEFAULT_TERMINAL = r"C:\intelFPGA_lite\18.1\quartus\bin64\nios2-terminal.exe" #Duong dan mac dinh cua nios2-terminal
TELEMETRY_FIELDS = ["timestamp", "setpoint", "measured", "duty", "state", "fault_source"] #Cac truong cua dong TELEMETRY theo giao thuc
PLOT_WINDOW_SECONDS = 10 #Do thi hien 10 giay gan nhat
REFRESH_MILLISECONDS = 100 #Cap nhat giao dien 10 lan moi giay
MAXIMUM_POINTS = 2000 #So diem giu trong bo nho, du cho 40 giay o 50 dong moi giay
MAXIMUM_LINES_PER_REFRESH = 500 #So dong xu ly toi da moi lan cap nhat, tranh giao dien bi dung
VOLTAGE_AXIS_MAXIMUM = 3500 #Truc dien ap, mV
DUTY_AXIS_MAXIMUM = 1000 #Truc duty, phan nghin
MOTOR_AXIS_MAXIMUM = 1500 #Truc dong dien (mA) va bien do am (mV)


class TerminalConnection: #Ket noi voi board qua nios2-terminal
    def __init__(self, terminal_path, lines):
        self.lines = lines #Hang doi nhan cac dong tu board
        self.process = subprocess.Popen([terminal_path], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)) #Khong mo them cua so console tren Windows
        self.thread = threading.Thread(target=self.read_lines, daemon=True)
        self.thread.start()

    def read_lines(self): #Chay o luong rieng: dua tung dong vao hang doi
        for line in self.process.stdout:
            self.lines.put(line.rstrip())
        self.lines.put(None) #Bao ket noi da dong

    def send(self, command): #Gui 1 lenh theo giao thuc
        try:
            self.process.stdin.write(command + "\n")
            self.process.stdin.flush()
        except (OSError, ValueError): #nios2-terminal da thoat
            self.lines.put(None)

    def close(self): #Dong ket noi
        self.process.terminate()


class ReplayConnection: #Phat lai file da ghi, dung khi khong co board
    def __init__(self, path, lines):
        self.lines = lines #Hang doi nhan cac dong
        with open(path) as replay_file:
            self.recorded = [line.rstrip() for line in replay_file]
        self.running = True
        self.thread = threading.Thread(target=self.read_lines, daemon=True)
        self.thread.start()

    def read_lines(self): #Dua tung dong vao hang doi theo dung nhip thoi gian goc cua TELEMETRY
        previous_timestamp = None
        for line in self.recorded:
            if not self.running:
                return
            fields = line.split(",")
            if fields[0] == "TELEMETRY" and len(fields) == 7 and fields[1].isdigit():
                timestamp = int(fields[1])
                if previous_timestamp is not None:
                    time.sleep(max(0, min(1, (timestamp - previous_timestamp) / 1000))) #Cho bang khoang cach thoi gian goc, toi da 1 giay
                previous_timestamp = timestamp
            self.lines.put(line)
        self.lines.put(None)

    def send(self, command): #Che do phat lai khong gui duoc lenh
        self.lines.put("REPLAY: command not sent: " + command)

    def close(self):
        self.running = False


class RecordWindow(tk.Toplevel): #Cua so hien 1 lan ghi mau tho bang DMA: dang song va pho tan so
    def __init__(self, parent, channel, period_nanoseconds, lost_count, samples):
        super().__init__(parent)
        self.title(f"AEGIS Record - channel {channel}")
        self.times = numpy.arange(len(samples)) * period_nanoseconds / 1e6 #Thoi gian, ms
        self.samples = numpy.array(samples) #Dien ap, mV
        window = numpy.hanning(len(samples)) #Cua so Hann, giam ro ri pho
        spectrum = numpy.abs(numpy.fft.rfft((self.samples - self.samples.mean()) * window)) * 2 / window.sum() #Bien do, mV
        frequencies = numpy.fft.rfftfreq(len(samples), period_nanoseconds / 1e9) #Tan so, Hz
        peak = spectrum.argmax() #Vi tri dinh cao nhat
        figure = Figure(figsize=(9, 6), dpi=100)
        wave_axis = figure.add_subplot(2, 1, 1)
        wave_axis.plot(self.times, self.samples, linewidth=0.8)
        wave_axis.set_xlabel("Time (ms)")
        wave_axis.set_ylabel("Voltage (mV)")
        wave_axis.set_title(f"{len(samples)} samples written by DMA, {lost_count} lost")
        wave_axis.grid(True)
        spectrum_axis = figure.add_subplot(2, 1, 2)
        spectrum_axis.plot(frequencies / 1000, spectrum, linewidth=0.8)
        spectrum_axis.set_xlabel("Frequency (kHz)")
        spectrum_axis.set_ylabel("Amplitude (mV)")
        spectrum_axis.set_title(f"Highest peak: {frequencies[peak]:.0f} Hz, {spectrum[peak]:.0f} mV")
        spectrum_axis.grid(True)
        figure.tight_layout()
        canvas = FigureCanvasTkAgg(figure, master=self)
        toolbar = NavigationToolbar2Tk(canvas, self, pack_toolbar=False) #Phong to, keo va luu hinh
        toolbar.pack(side=tk.BOTTOM, fill=tk.X)
        ttk.Button(self, text="Save samples to CSV", command=self.save_samples).pack(side=tk.BOTTOM, pady=4)
        canvas.get_tk_widget().pack(fill=tk.BOTH, expand=True)

    def save_samples(self): #Luu mau tho ra CSV de dua vao bao cao
        path = filedialog.asksaveasfilename(parent=self, title="CSV file", defaultextension=".csv", filetypes=[("CSV files", "*.csv")])
        if not path:
            return
        with open(path, "w", newline="") as csv_file:
            writer = csv.writer(csv_file)
            writer.writerow(["time_milliseconds", "voltage_millivolts"])
            writer.writerows(zip(self.times.round(4), self.samples))
class StreamWindow(tk.Toplevel): #Cua so cap nhat lien tuc khi ghi bang 2 vung nho luan phien
    def __init__(self, parent, channel, period_nanoseconds, block_samples):
        super().__init__(parent)
        self.title(f"AEGIS Stream - channel {channel}")
        self.period_seconds = period_nanoseconds / 1e9 #Khoang cach giua 2 mau, giay
        self.block_samples = block_samples #So mau trong 1 nua vung nho
        self.first_crossing = None #(So lan, vi tri) cua lan di len dau tien, de tinh tan so trung binh
        self.previous_crossing = None #(So lan, vi tri) cua nua truoc, de tinh tan so tuc thoi
        self.values = {} #Nhan hien gia tri
        for row, name in enumerate(["Frequency now (Hz)", "Average frequency (Hz)", "Peak to peak (mV)", "Mean (mV)", "Samples recorded", "Processor busy (%)", "Overruns", "Samples lost"]):
            ttk.Label(self, text=name, font=("Segoe UI", 14)).grid(row=row, column=0, sticky=tk.W, padx=12, pady=4)
            self.values[name] = ttk.Label(self, text="-", width=12, anchor=tk.E, font=("Segoe UI", 18, "bold"))
            self.values[name].grid(row=row, column=1, sticky=tk.E, padx=12, pady=4)

    def calculate_frequency(self, first, last): #Tan so = so chu ky chia cho thoi gian giua 2 lan di len
        return (last[0] - first[0]) / ((last[1] - first[1]) * self.period_seconds)

    def add_block(self, index, minimum, maximum, mean, crossing_count, crossing_position, busy_microseconds): #Cap nhat theo 1 dong BLOCK
        crossing = (crossing_count, crossing_position)
        if crossing_count > 0:
            if self.first_crossing is None:
                self.first_crossing = crossing
            elif crossing_count > self.previous_crossing[0]:
                self.values["Frequency now (Hz)"].config(text=f"{self.calculate_frequency(self.previous_crossing, crossing):.1f}")
                self.values["Average frequency (Hz)"].config(text=f"{self.calculate_frequency(self.first_crossing, crossing):.2f}")
            self.previous_crossing = crossing
        self.values["Peak to peak (mV)"].config(text=str(maximum - minimum))
        self.values["Mean (mV)"].config(text=str(mean))
        self.values["Samples recorded"].config(text=str((index + 1) * self.block_samples))
        self.values["Processor busy (%)"].config(text=f"{busy_microseconds / 10000 / (self.block_samples * self.period_seconds):.1f}")

    def finish(self, block_count, overrun_count, lost_count): #Cap nhat theo dong STREAM_END
        self.values["Samples recorded"].config(text=str(block_count * self.block_samples))
        self.values["Overruns"].config(text=str(overrun_count))
        self.values["Samples lost"].config(text=str(lost_count))
class ReactionWindow(tk.Toplevel): #Cua so bieu do phan bo thoi gian phan ung cua CPU
    def __init__(self, parent, state, times):
        super().__init__(parent)
        self.title(f"AEGIS Reaction - {state}")
        self.times = times #Thoi gian phan ung tung lan, ns
        figure = Figure(figsize=(9, 5), dpi=100)
        axis = figure.add_subplot(1, 1, 1)
        axis.hist(numpy.array(times) / 1000, bins=50, log=True) #Truc dung dang log de thay duoc cac lan cham hiem gap
        axis.set_xlabel("Processor reaction time (us)")
        axis.set_ylabel("Number of faults")
        axis.set_title(f"{len(times)} faults in {state}: minimum {min(times)} ns, average {sum(times) / len(times):.0f} ns, maximum {max(times)} ns")
        axis.grid(True)
        figure.tight_layout()
        canvas = FigureCanvasTkAgg(figure, master=self)
        toolbar = NavigationToolbar2Tk(canvas, self, pack_toolbar=False) #Phong to va luu hinh
        toolbar.pack(side=tk.BOTTOM, fill=tk.X)
        ttk.Button(self, text="Save times to CSV", command=self.save_times).pack(side=tk.BOTTOM, pady=4)
        canvas.get_tk_widget().pack(fill=tk.BOTH, expand=True)

    def save_times(self): #Luu tung lan do ra CSV de dua vao bao cao
        path = filedialog.asksaveasfilename(parent=self, title="CSV file", defaultextension=".csv", filetypes=[("CSV files", "*.csv")])
        if not path:
            return
        with open(path, "w", newline="") as csv_file:
            writer = csv.writer(csv_file)
            writer.writerow(["index", "reaction_nanoseconds"])
            writer.writerows(enumerate(self.times))
class SpectrumWindow(tk.Toplevel): #Cua so pho tan so do mach FFT tren FPGA tinh
    def __init__(self, parent, channel):
        super().__init__(parent)
        self.title(f"Hardware spectrum of channel {channel}")
        self.channel = channel
        self.live = tk.BooleanVar(value=False) #Bat thi tu do lai lien tuc
        ttk.Checkbutton(self, text="Live", variable=self.live, command=parent.request_spectrum).pack(anchor=tk.W, padx=8, pady=4)
        self.summary = ttk.Label(self) #Dinh lon nhat va thoi gian tinh
        self.summary.pack(anchor=tk.W, padx=8)
        figure = Figure(figsize=(8, 5), dpi=100)
        self.axis = figure.add_subplot(1, 1, 1)
        self.line, = self.axis.plot([], [])
        self.axis.set_xlabel("Frequency (kHz)")
        self.axis.set_ylabel("Amplitude (mV)")
        self.axis.grid(True)
        self.canvas = FigureCanvasTkAgg(figure, master=self)
        self.canvas.get_tk_widget().pack(fill=tk.BOTH, expand=True)
        NavigationToolbar2Tk(self.canvas, self)

    def show(self, header, amplitudes): #header: be rong o tan so (mHz), so o, thoi gian phan cung, ke ca chep, CPU (ns), chenh lech (mV)
        bin_width, count, hardware_time, total_time, software_time, difference = header
        frequencies = [index * bin_width / 1e6 for index in range(count)] #kHz
        self.line.set_data(frequencies, amplitudes)
        self.axis.set_xlim(0, frequencies[-1])
        self.axis.set_ylim(0, max(10, 1.2 * max(amplitudes)))
        peak = max(range(1, count), key=lambda index: amplitudes[index]) #Bo o 0
        text = f"Largest peak: {frequencies[peak] * 1000:.0f} Hz, {amplitudes[peak]:.0f} mV.  Hardware: {hardware_time / 1e6:.3f} ms, {total_time / 1e6:.2f} ms with data copy"
        if software_time > 0: #Co chay CPU de so sanh
            text += f".  Processor: {software_time / 1e6:.1f} ms, largest difference {difference} mV"
        self.summary.config(text=text)
        self.canvas.draw_idle()
class MonitorApplication(tk.Tk): #Cua so chinh
    def __init__(self, terminal_path):
        super().__init__()
        self.title("AEGIS Monitor")
        self.terminal_path = terminal_path #Duong dan nios2-terminal
        self.lines = queue.Queue() #Cac dong nhan duoc, cho giao dien xu ly
        self.connection = None #Ket noi hien tai
        self.log_file = None #File CSV dang ghi
        self.log_writer = None
        self.sample_count = 0 #So dong SAMPLE cua khoi CAPTURE dang nhan
        self.record_header = None #Cac truong cua dong RECORD dang nhan
        self.record_samples = [] #Mau tho cua khoi RECORD dang nhan, mV
        self.stream_window = None #Cua so cua lan STREAM gan nhat
        self.reaction_state = "" #Trang thai he thong luc do thoi gian phan ung
        self.reaction_count = "0" #So lan do ma board bao
        self.reaction_times = [] #Thoi gian phan ung cua khoi REACTION dang nhan, ns
        self.spectrum_header = None #Cac truong cua dong SPECTRUM dang nhan
        self.spectrum_amplitudes = [] #Bien do cua khoi SPECTRUM dang nhan, mV
        self.spectrum_window = None #Cua so pho gan nhat
        self.times = deque(maxlen=MAXIMUM_POINTS) #Thoi gian, giay
        self.setpoints = deque(maxlen=MAXIMUM_POINTS) #Diem dat, mV
        self.measured = deque(maxlen=MAXIMUM_POINTS) #Gia tri do, mV
        self.duties = deque(maxlen=MAXIMUM_POINTS) #Duty, phan nghin
        self.monitor_times = deque(maxlen=MAXIMUM_POINTS) #Thoi gian cua cac dong MONITOR, giay
        self.motor_duties = deque(maxlen=MAXIMUM_POINTS) #Duty dong co, phan nghin
        self.currents = deque(maxlen=MAXIMUM_POINTS) #Dong dien dong co, mA
        self.tone_levels = deque(maxlen=MAXIMUM_POINTS) #Bien do am can tim, mV
        self.build_controls()
        self.build_plot()
        self.protocol("WM_DELETE_WINDOW", self.on_close)
        self.after(REFRESH_MILLISECONDS, self.refresh)

    def build_controls(self): #Tao khung dieu khien ben trai
        panel = ttk.Frame(self, padding=8)
        panel.pack(side=tk.LEFT, fill=tk.Y)
        connection_frame = ttk.LabelFrame(panel, text="Connection", padding=6)
        connection_frame.pack(fill=tk.X, pady=4)
        for text, command in (("Connect to board", self.connect_board), ("Open recording", self.open_replay), ("Disconnect", self.disconnect)):
            ttk.Button(connection_frame, text=text, command=command).pack(side=tk.LEFT, fill=tk.X, expand=True) #3 nut nam ngang de con cho cho khung Messages
        status_frame = ttk.LabelFrame(panel, text="Status", padding=6)
        status_frame.pack(fill=tk.X, pady=4)
        self.status_values = {} #Nhan hien gia tri trang thai
        names = ["State", "Fault source", "Setpoint (mV)", "Measured (mV)", "Duty (%)", "Motor duty (%)", "Motor current (mA)", "Tone level (mV)"]
        for index, name in enumerate(names): #2 cot, moi cot 4 gia tri
            ttk.Label(status_frame, text=name).grid(row=index % 4, column=index // 4 * 2, sticky=tk.W)
            self.status_values[name] = ttk.Label(status_frame, text="-", width=10)
            self.status_values[name].grid(row=index % 4, column=index // 4 * 2 + 1, sticky=tk.W, padx=(6, 0))
        buttons = ttk.Frame(panel) #Nam ngoai 2 trang lenh de luc nao cung bam duoc Stop
        buttons.pack(fill=tk.X, pady=4)
        for column, command in enumerate(["RUN", "STOP", "CLEAR", "STATUS"]):
            ttk.Button(buttons, text=command.capitalize(), width=7, command=lambda command=command: self.send(command)).grid(row=0, column=column)
        tabs = ttk.Notebook(panel) #Chia lenh thanh 2 trang de khung ben trai khong qua dai
        tabs.pack(fill=tk.X, pady=4)
        command_frame = ttk.Frame(tabs, padding=6)
        tabs.add(command_frame, text="Commands")
        monitoring_frame = ttk.Frame(tabs, padding=6)
        tabs.add(monitoring_frame, text="Motor and microphone")
        self.setpoint_entry = self.add_command_row(command_frame, "Setpoint (mV)", ["1650"], "SET")
        self.gain_entries = self.add_command_row(command_frame, "Gains x1000 (P, I)", ["300", "30"], "GAIN")
        self.threshold_entries = self.add_command_row(command_frame, "Thresholds (high, low)", ["3200", "0"], "THRESHOLD")
        self.rate_entry = self.add_command_row(command_frame, "Telemetry rate (per second)", ["20"], "RATE")
        self.capture_entry = self.add_command_row(command_frame, "Capture step to (mV)", ["2000"], "CAPTURE")
        self.record_entry = self.add_command_row(command_frame, "Record channel by DMA", ["1"], "RECORD")
        self.benchmark_entry = self.add_command_row(command_frame, "Compare CPU, FIFO, DMA", ["500"], "BENCHMARK")
        self.stream_entries = self.add_command_row(command_frame, "Stream (channel, seconds)", ["1", "10"], "STREAM")
        self.reaction_entry = self.add_command_row(command_frame, "Reaction time (faults)", ["1000"], "REACTION")
        self.spectrum_entries = self.add_command_row(command_frame, "Spectrum (channel, compare)", ["1", "1"], "SPECTRUM")
        self.mode_entry = self.add_command_row(monitoring_frame, "Hardware control (0, 1)", ["1"], "MODE")
        self.monitor_entry = self.add_command_row(monitoring_frame, "Motor monitoring (0, 1)", ["1"], "MONITOR")
        self.motor_entry = self.add_command_row(monitoring_frame, "Motor duty (0 to 800)", ["400"], "MOTOR")
        self.current_entry = self.add_command_row(monitoring_frame, "Current limit (mA)", ["800"], "CURRENT")
        self.tone_entries = self.add_command_row(monitoring_frame, "Tone (Hz, limit in mV)", ["1000", "300"], "TONE")
        self.clap_entry = self.add_command_row(monitoring_frame, "Clap stop (mV, 0 off)", ["600"], "CLAP")
        self.open_entry = self.add_command_row(monitoring_frame, "Lost current (mA, 0 off)", ["0"], "OPEN")
        self.filter_entry = self.add_command_row(monitoring_frame, "Microphone filter (0, 1)", ["1"], "FILTER")
        self.hang_entry = self.add_command_row(monitoring_frame, "Hang processor (seconds)", ["10"], "HANG")
        self.history_entry = self.add_command_row(monitoring_frame, "Long recording (0, 1)", ["1"], "HISTORY")
        self.replay_entries = self.add_command_row(monitoring_frame, "Replay (channel, ms, step)", ["1", "1100", "1"], "REPLAY")
        self.memory_entry = self.add_command_row(monitoring_frame, "Test the SDRAM", [], "MEMORY")
        self.log_button = ttk.Button(panel, text="Start CSV logging", command=self.toggle_logging)
        self.log_button.pack(fill=tk.X, pady=4)
        message_frame = ttk.LabelFrame(panel, text="Messages", padding=6)
        message_frame.pack(fill=tk.BOTH, expand=True, pady=4)
        self.message_list = tk.Listbox(message_frame, width=42, height=12)
        self.message_list.pack(fill=tk.BOTH, expand=True)

    def add_command_row(self, parent, label, defaults, command): #Tao 1 dong: nhan, o nhap so, nut gui lenh
        row = ttk.Frame(parent)
        row.pack(fill=tk.X, pady=(4, 0))
        ttk.Label(row, text=label, width=24).pack(side=tk.LEFT) #Nhan nam cung hang voi o nhap de con cho cho khung Messages
        entries = []
        for value in defaults:
            entry = ttk.Entry(row, width=6)
            entry.insert(0, value)
            entry.pack(side=tk.LEFT, padx=(0, 4))
            entries.append(entry)
        ttk.Button(row, text="Send", width=6, command=lambda: self.send_with_arguments(command, entries)).pack(side=tk.RIGHT)
        return entries

    def build_plot(self): #Tao do thi ben phai: dien ap o tren, duty o duoi
        self.figure = Figure(figsize=(8, 6), dpi=100)
        self.voltage_axis = self.figure.add_subplot(3, 1, 1)
        self.duty_axis = self.figure.add_subplot(3, 1, 2, sharex=self.voltage_axis)
        self.motor_axis = self.figure.add_subplot(3, 1, 3, sharex=self.voltage_axis)
        self.setpoint_line, = self.voltage_axis.plot([], [], label="Setpoint", linestyle="--")
        self.measured_line, = self.voltage_axis.plot([], [], label="Measured")
        self.duty_line, = self.duty_axis.plot([], [], label="Duty")
        self.motor_duty_line, = self.duty_axis.plot([], [], label="Motor duty")
        self.current_line, = self.motor_axis.plot([], [], label="Motor current (mA)")
        self.tone_line, = self.motor_axis.plot([], [], label="Tone level (mV)")
        self.voltage_axis.set_ylabel("Voltage (mV)")
        self.voltage_axis.set_ylim(0, VOLTAGE_AXIS_MAXIMUM)
        self.duty_axis.set_ylabel("Duty (per mille)")
        self.duty_axis.set_ylim(0, DUTY_AXIS_MAXIMUM)
        self.motor_axis.set_ylabel("Motor, microphone")
        self.motor_axis.set_ylim(0, MOTOR_AXIS_MAXIMUM)
        self.motor_axis.set_xlabel("Time (s)")
        for axis in (self.voltage_axis, self.duty_axis, self.motor_axis):
            axis.legend(loc="upper left")
            axis.grid(True)
        self.figure.tight_layout()
        self.canvas = FigureCanvasTkAgg(self.figure, master=self)
        self.toolbar = NavigationToolbar2Tk(self.canvas, self, pack_toolbar=False) #Thanh cong cu: Home, Back, Forward, Pan, Zoom, Save
        self.toolbar.pack(side=tk.BOTTOM, fill=tk.X) #Dat thanh cong cu duoi do thi, phai pack truoc do thi
        self.canvas.get_tk_widget().pack(side=tk.RIGHT, fill=tk.BOTH, expand=True)

    def add_message(self, text): #Them 1 dong vao khung Messages, giu 200 dong gan nhat
        self.message_list.insert(tk.END, text)
        if self.message_list.size() > 200:
            self.message_list.delete(0)
        self.message_list.see(tk.END)

    def connect_board(self): #Mo ket noi that qua nios2-terminal
        self.disconnect()
        try:
            self.connection = TerminalConnection(self.terminal_path, self.lines)
            self.add_message("Connected through " + self.terminal_path)
        except OSError as error: #Khong tim thay nios2-terminal
            messagebox.showerror("AEGIS Monitor", f"Cannot start nios2-terminal:\n{error}")

    def open_replay(self, path=None): #Phat lai file da ghi
        if path is None:
            path = filedialog.askopenfilename(title="Recorded session", filetypes=[("Text files", "*.txt"), ("All files", "*.*")])
            if not path:
                return
        self.disconnect()
        self.clear_data()
        self.connection = ReplayConnection(path, self.lines)
        self.add_message("Replaying " + path)

    def disconnect(self): #Dong ket noi hien tai neu co
        if self.connection is not None:
            self.connection.close()
            self.connection = None
            self.add_message("Disconnected")

    def clear_data(self): #Xoa du lieu do thi
        for data in (self.times, self.setpoints, self.measured, self.duties, self.monitor_times, self.motor_duties, self.currents, self.tone_levels):
            data.clear()

    def send(self, command): #Gui lenh neu dang ket noi
        if self.connection is None:
            self.add_message("Not connected")
            return
        self.connection.send(command)
        self.add_message("> " + command)

    def send_with_arguments(self, command, entries): #Kiem tra cac o nhap la so nguyen roi gui lenh
        values = [entry.get().strip() for entry in entries]
        if not all(value.isdigit() for value in values):
            messagebox.showerror("AEGIS Monitor", "Arguments must be non-negative integers")
            return
        self.send(",".join([command] + values))

    def toggle_logging(self): #Bat tat ghi TELEMETRY ra CSV
        if self.log_file is None:
            path = filedialog.asksaveasfilename(title="CSV file", defaultextension=".csv", filetypes=[("CSV files", "*.csv")])
            if not path:
                return
            self.log_file = open(path, "w", newline="")
            self.log_writer = csv.writer(self.log_file)
            self.log_writer.writerow(TELEMETRY_FIELDS)
            self.log_button.config(text="Stop CSV logging")
            self.add_message("Logging to " + path)
        else:
            self.log_file.close()
            self.log_file = None
            self.log_writer = None
            self.log_button.config(text="Start CSV logging")
            self.add_message("Logging stopped")

    def handle_line(self, line): #Xu ly 1 dong nhan duoc theo loai tin nhan
        fields = line.split(",")
        if fields[0] == "TELEMETRY" and len(fields) == 7:
            try:
                timestamp, setpoint, measured, duty = (int(value) for value in fields[1:5])
            except ValueError: #Dong bi loi, bo qua
                return
            if self.times and timestamp / 1000 < self.times[-1]: #Board vua reset, thoi gian dem lai tu 0 nen xoa du lieu cu
                self.clear_data()
            self.times.append(timestamp / 1000)
            self.setpoints.append(setpoint)
            self.measured.append(measured)
            self.duties.append(duty)
            self.status_values["State"].config(text=fields[5])
            self.status_values["Fault source"].config(text=fields[6])
            self.status_values["Setpoint (mV)"].config(text=str(setpoint))
            self.status_values["Measured (mV)"].config(text=str(measured))
            self.status_values["Duty (%)"].config(text=f"{duty / 10:.1f}")
            if self.log_writer is not None:
                self.log_writer.writerow(fields[1:])
        elif fields[0] == "MONITOR" and len(fields) == 5: #MONITOR,<timestamp>,<motor_duty>,<current>,<tone_level>
            try:
                timestamp, motor_duty, current, tone_level = (int(value) for value in fields[1:5])
            except ValueError: #Dong bi loi, bo qua
                return
            self.monitor_times.append(timestamp / 1000)
            self.motor_duties.append(motor_duty)
            self.currents.append(current)
            self.tone_levels.append(tone_level)
            self.status_values["Motor duty (%)"].config(text=f"{motor_duty / 10:.1f}")
            self.status_values["Motor current (mA)"].config(text=str(current))
            self.status_values["Tone level (mV)"].config(text=str(tone_level))
        elif fields[0] == "SAMPLE": #Dem mau thay vi in tung dong
            self.sample_count += 1
        elif fields[0] == "CAPTURE":
            self.sample_count = 0
            self.add_message(line)
        elif fields[0] == "CAPTURE_END":
            self.add_message(f"CAPTURE_END ({self.sample_count} samples, analyze with telemetry_logger.py)")
        elif fields[0] == "RECORD" and len(fields) == 6: #RECORD,<timestamp>,<channel>,<sample_period>,<count>,<lost>
            try:
                self.record_header = [int(value) for value in fields[2:6]]
            except ValueError: #Dong bi loi, bo qua lan ghi nay
                self.record_header = None
            self.record_samples = []
            self.add_message(line)
        elif fields[0] == "RAW" and len(fields) == 3: #RAW,<index>,<3 chu so hex cho moi mau>
            try:
                self.record_samples += [int(fields[2][position:position + 3], 16) for position in range(0, len(fields[2]), 3)]
            except ValueError: #Dong bi loi, finish_record se bao thieu mau
                pass
        elif fields[0] == "RECORD_END":
            self.finish_record()
        elif fields[0] == "STREAM" and len(fields) == 5: #STREAM,<timestamp>,<channel>,<sample_period>,<block_samples>
            try:
                self.stream_window = StreamWindow(self, *[int(value) for value in fields[2:5]])
            except ValueError: #Dong bi loi, bo qua lan ghi nay
                self.stream_window = None
            self.add_message(line)
        elif fields[0] in ("BLOCK", "STREAM_END"): #Ket qua 1 nua vung nho, hoac tong ket
            try:
                if self.stream_window is not None and len(fields) == 8:
                    self.stream_window.add_block(*[int(value) for value in fields[1:8]])
                elif self.stream_window is not None and len(fields) == 4:
                    self.stream_window.finish(*[int(value) for value in fields[1:4]])
            except (ValueError, tk.TclError): #Dong bi loi hoac cua so da dong
                pass
            if fields[0] == "STREAM_END":
                self.add_message(line)
        elif fields[0] == "SPECTRUM" and len(fields) == 9: #SPECTRUM,<timestamp>,<channel>,<bin_width>,<count>,<hardware>,<total>,<software>,<difference>
            try:
                self.spectrum_header = [int(value) for value in fields[2:9]]
            except ValueError: #Dong bi loi, bo qua lan do nay
                self.spectrum_header = None
            self.spectrum_amplitudes = []
        elif fields[0] == "BIN" and len(fields) == 3: #BIN,<index>,<4 chu so hex cho moi bien do, mV nhan 16>
            try:
                self.spectrum_amplitudes += [int(fields[2][position:position + 4], 16) / 16 for position in range(0, len(fields[2]), 4)]
            except ValueError: #Dong bi loi, finish_spectrum se bo qua
                pass
        elif fields[0] == "SPECTRUM_END":
            self.finish_spectrum()
        elif fields[0] == "REACTION" and len(fields) == 4: #REACTION,<timestamp>,<state>,<count>
            self.reaction_state = fields[2]
            self.reaction_count = fields[3]
            self.reaction_times = []
            self.add_message(line)
        elif fields[0] == "TIME" and len(fields) == 3: #TIME,<index>,<nanoseconds>
            if fields[2].isdigit(): #Dong bi loi thi bo qua, dong tong ket se bao thieu
                self.reaction_times.append(int(fields[2]))
        elif fields[0] == "REACTION_END":
            self.add_message(f"REACTION_END ({len(self.reaction_times)} of {self.reaction_count} results)")
            if self.reaction_times:
                ReactionWindow(self, self.reaction_state, self.reaction_times)
        elif line:
            self.add_message(line) #INFO, OK, ERROR, FAULT va cac dong khac
    
    def finish_spectrum(self): #Da nhan SPECTRUM_END: ve len cua so, neu dang Live thi do tiep
        if self.spectrum_header is None or len(self.spectrum_amplitudes) != self.spectrum_header[2]:
            self.add_message("SPECTRUM incomplete")
            return
        channel = self.spectrum_header[0]
        if self.spectrum_window is None or not self.spectrum_window.winfo_exists() or self.spectrum_window.channel != channel:
            self.spectrum_window = SpectrumWindow(self, channel)
        self.spectrum_window.show(self.spectrum_header[1:], self.spectrum_amplitudes)
        self.request_spectrum()

    def request_spectrum(self): #Che do Live: gui lenh tiep theo, khong ghi vao khung Messages
        window = self.spectrum_window
        if self.connection is not None and window is not None and window.winfo_exists() and window.live.get():
            self.connection.send(f"SPECTRUM,{window.channel},0")

    def finish_record(self): #Da nhan RECORD_END: kiem tra du mau roi mo cua so
        if self.record_header is None:
            return
        channel, period_nanoseconds, count, lost_count = self.record_header
        if len(self.record_samples) == count and count > 0:
            RecordWindow(self, channel, period_nanoseconds, lost_count, self.record_samples)
            self.add_message(f"RECORD_END ({count} samples, {lost_count} lost)")
        else:
            self.add_message(f"RECORD incomplete: {len(self.record_samples)} of {count} samples")
        self.record_header = None
        self.record_samples = []
    def refresh(self): #Chay dinh ky: xu ly cac dong moi va ve lai do thi
        processed = 0
        while processed < MAXIMUM_LINES_PER_REFRESH:
            try:
                line = self.lines.get_nowait()
            except queue.Empty:
                break
            if line is None: #Ket noi da dong
                self.add_message("Connection closed")
                self.connection = None
            else:
                self.handle_line(line)
            processed += 1
        if processed > 0 and self.times:
            self.setpoint_line.set_data(self.times, self.setpoints)
            self.measured_line.set_data(self.times, self.measured)
            self.duty_line.set_data(self.times, self.duties)
            self.motor_duty_line.set_data(self.monitor_times, self.motor_duties)
            self.current_line.set_data(self.monitor_times, self.currents)
            self.tone_line.set_data(self.monitor_times, self.tone_levels)
            latest = self.times[-1]
            if not self.toolbar.mode: #Chi tu cuon theo thoi gian khi khong bat Zoom hay Pan
                self.voltage_axis.set_xlim(max(0, latest - PLOT_WINDOW_SECONDS), max(PLOT_WINDOW_SECONDS, latest))
            self.canvas.draw_idle()
        self.after(REFRESH_MILLISECONDS, self.refresh)

    def on_close(self): #Dong cua so: dong ket noi va file CSV
        self.disconnect()
        if self.log_file is not None:
            self.log_file.close()
        self.destroy()


def main(): #Chuong trinh chinh
    parser = argparse.ArgumentParser(description="AEGIS monitoring application")
    parser.add_argument("--terminal", default=DEFAULT_TERMINAL, help="path of nios2-terminal")
    parser.add_argument("--replay", help="recorded session to replay at start-up (offline mode)")
    arguments = parser.parse_args()
    application = MonitorApplication(arguments.terminal)
    if arguments.replay:
        application.open_replay(arguments.replay)
    application.mainloop()


if __name__ == "__main__":
    main()