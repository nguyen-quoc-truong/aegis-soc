import argparse #Doc tham so dong lenh
import csv #Ghi file CSV
import subprocess #Chay nios2-terminal
import threading #Doc du lieu song song voi viec gui lenh
import time #Do va cho thoi gian

DEFAULT_TERMINAL = r"C:\intelFPGA_lite\18.1\quartus\bin64\nios2-terminal.exe" #Duong dan mac dinh cua nios2-terminal
TELEMETRY_FIELDS = ["timestamp", "setpoint", "measured", "duty", "state", "fault_source"] #Cac truong cua dong TELEMETRY theo giao thuc
STEP_SCENARIO = [ #Kich ban do dap ung buoc bang TELEMETRY: lenh va so giay cho sau lenh
    ("RATE,50", 0.5), #TELEMETRY 50 dong moi giay, 20 ms mot diem
    ("SET,500", 0.5), #Diem dat ban dau
    ("RUN", 1.5), #Bat vong dieu khien, buoc tu 0 len 500 mV
    ("SET,1500", 1.5), #Buoc len 1000 mV
    ("SET,2500", 1.5), #Buoc len 1000 mV o vung cao
    ("SET,1000", 1.5), #Buoc xuong 1500 mV
    ("STOP", 0.5), #Ket thuc
]
CAPTURE_SCENARIO = [ #Kich ban bat dap ung buoc bang FIFO: lenh va so giay cho sau lenh
    ("RATE,5", 0.5), #Giam TELEMETRY cho de theo doi
    ("SET,500", 0.5), #Diem dat ban dau
    ("RUN", 1.5), #Chay va cho xac lap
    ("CAPTURE,1500", 3.0), #Buoc len 1500 mV, cho gui het 256 mau
    ("CAPTURE,1000", 3.0), #Buoc xuong 1000 mV
    ("STOP", 0.5), #Ket thuc
]
SETTLING_BAND_RATIO = 0.02 #Dai xac lap 2 phan tram do lon buoc
SETTLING_BAND_MINIMUM = 20 #Dai xac lap khong nho hon 20 mV vi nhieu ADC
FINAL_SAMPLE_COUNT = 10 #So mau cuoi dung de tinh gia tri xac lap


def parse_telemetry(line): #Tach 1 dong TELEMETRY thanh tu dien, tra ve None neu khong phai TELEMETRY hop le
    fields = line.strip().split(",")
    if len(fields) != 7 or fields[0] != "TELEMETRY":
        return None
    try:
        return {
            "timestamp": int(fields[1]),
            "setpoint": int(fields[2]),
            "measured": int(fields[3]),
            "duty": int(fields[4]),
            "state": fields[5],
            "fault_source": fields[6],
        }
    except ValueError: #Dong bi loi giua chung, bo qua
        return None


def parse_captures(lines): #Tach cac khoi CAPTURE ... CAPTURE_END
    captures = []
    current = None #Khoi dang doc
    for line in lines:
        fields = line.strip().split(",")
        try:
            if fields[0] == "CAPTURE" and len(fields) == 6:
                current = {"timestamp": int(fields[1]), "from": int(fields[2]), "to": int(fields[3]), "period": int(fields[4]), "samples": []}
            elif fields[0] == "SAMPLE" and len(fields) == 3 and current is not None:
                current["samples"].append(int(fields[2]))
            elif fields[0] == "CAPTURE_END" and current is not None:
                captures.append(current)
                current = None
        except ValueError: #Dong bi loi, bo ca khoi
            current = None
    return captures


def capture_to_rows(capture): #Doi 1 khoi CAPTURE thanh cac dong giong TELEMETRY, thoi gian tinh bang micro giay
    period = capture["period"] / 1000 #Khoang cach giua 2 mau, us
    rows = [{"timestamp": -period, "setpoint": capture["from"], "measured": capture["samples"][0], "duty": 0, "state": "RUN", "fault_source": "NONE"}] #Mau truoc buoc, cho ham phan tich biet gia tri ban dau
    for index, value in enumerate(capture["samples"]):
        rows.append({"timestamp": index * period, "setpoint": capture["to"], "measured": value, "duty": 0, "state": "RUN", "fault_source": "NONE"})
    return rows


def save_csv(rows, output_path): #Ghi cac dong TELEMETRY ra file CSV
    with open(output_path, "w", newline="") as output_file:
        writer = csv.DictWriter(output_file, fieldnames=TELEMETRY_FIELDS)
        writer.writeheader()
        writer.writerows(rows)


def save_capture_csv(captures, output_path): #Ghi cac khoi CAPTURE ra file CSV, moi cot la 1 lan bat
    with open(output_path, "w", newline="") as output_file:
        writer = csv.writer(output_file)
        writer.writerow(["time_microseconds"] + [f'{capture["from"]}_to_{capture["to"]}' for capture in captures])
        length = max(len(capture["samples"]) for capture in captures)
        for index in range(length):
            time_value = index * captures[0]["period"] / 1000 #Thoi gian cua mau, us
            writer.writerow([time_value] + [capture["samples"][index] if index < len(capture["samples"]) else "" for capture in captures])


def analyze_steps(rows): #Tim cac lan doi diem dat khi dang RUN va tinh cac chi so dap ung buoc
    results = []
    change_indices = [index for index in range(1, len(rows)) if rows[index]["state"] == "RUN" and (rows[index]["setpoint"] != rows[index - 1]["setpoint"] or rows[index - 1]["state"] != "RUN")] #Chi so cac mau bat dau 1 buoc
    for number, start in enumerate(change_indices):
        end = change_indices[number + 1] if number + 1 < len(change_indices) else len(rows) #Buoc ket thuc o lan doi tiep theo
        segment = [row for row in rows[start:end] if row["state"] == "RUN"]
        if len(segment) < FINAL_SAMPLE_COUNT + 2: #Qua it mau de tinh
            continue
        initial = rows[start - 1]["measured"] #Gia tri truoc buoc
        target = segment[0]["setpoint"] #Diem dat moi
        final = sum(row["measured"] for row in segment[-FINAL_SAMPLE_COUNT:]) / FINAL_SAMPLE_COUNT #Gia tri xac lap
        step = final - initial #Do lon buoc thuc te, co dau
        if abs(step) < 1:
            continue
        start_time = rows[start - 1]["timestamp"] #Moc thoi gian cua buoc
        progress = [((row["measured"] - initial) / step, row["timestamp"] - start_time) for row in segment] #Ty le da di duoc va thoi gian
        time_10 = next((elapsed for ratio, elapsed in progress if ratio >= 0.1), None) #Luc dat 10 phan tram
        time_90 = next((elapsed for ratio, elapsed in progress if ratio >= 0.9), None) #Luc dat 90 phan tram
        peak = max(ratio for ratio, elapsed in progress) #Vuot xa nhat theo chieu cua buoc
        band = max(SETTLING_BAND_RATIO * abs(step), SETTLING_BAND_MINIMUM) #Do rong dai xac lap, mV
        settling = 0
        for row in segment:
            if abs(row["measured"] - final) > band: #Con ngoai dai thi chua xac lap
                settling = row["timestamp"] - start_time
        results.append({
            "from": initial,
            "to": target,
            "rise_time": None if time_10 is None or time_90 is None else time_90 - time_10,
            "overshoot": max(0.0, (peak - 1) * 100),
            "settling_time": settling,
            "steady_state_error": target - final,
            "samples": len(segment),
        })
    return results


def print_results(results, unit): #In bang ket qua, unit la don vi thoi gian
    print()
    print(f"From (mV)  To (mV)  Rise time ({unit})  Overshoot (%)  Settling time ({unit})  Steady-state error (mV)  Samples")
    for result in results:
        rise = "-" if result["rise_time"] is None else f'{result["rise_time"]:.1f}'
        print(f'{result["from"]:9}  {result["to"]:7}  {rise:>14}  {result["overshoot"]:13.1f}  {result["settling_time"]:18.1f}  {result["steady_state_error"]:23.1f}  {result["samples"]:7}')


def capture(terminal_path, raw_path, scenario): #Chay nios2-terminal, gui kich ban, luu toan bo chu nhan duoc vao raw_path
    process = subprocess.Popen([terminal_path], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1) #Ong dan vao va ra cua nios2-terminal
    lines = [] #Tat ca cac dong nhan duoc

    def reader(): #Chay o luong rieng: doc tung dong va in ra man hinh
        for line in process.stdout:
            lines.append(line)
            if not line.startswith(("TELEMETRY", "SAMPLE")): #Khong in dong TELEMETRY va SAMPLE cho de nhin
                print("< " + line.rstrip())

    reader_thread = threading.Thread(target=reader, daemon=True)
    reader_thread.start()
    time.sleep(2) #Cho nios2-terminal ket noi voi board
    for command, wait in scenario:
        print("> " + command)
        process.stdin.write(command + "\n") #Gui lenh theo giao thuc
        process.stdin.flush()
        time.sleep(wait)
    time.sleep(0.5) #Nhan not cac dong cuoi
    process.terminate()
    reader_thread.join(timeout=2)
    with open(raw_path, "w") as raw_file: #Luu ban goc de phan tich lai khi can
        raw_file.writelines(lines)
    return lines


def main(): #Chuong trinh chinh
    parser = argparse.ArgumentParser(description="Record AEGIS telemetry and measure the step response")
    parser.add_argument("--terminal", default=DEFAULT_TERMINAL, help="path of nios2-terminal")
    parser.add_argument("--output", default="step_response.csv", help="CSV output file")
    parser.add_argument("--parse", help="analyze an existing text capture instead of running nios2-terminal")
    parser.add_argument("--mode", choices=["step", "capture"], default="step", help="step: TELEMETRY at 20 ms; capture: FIFO at 160 us")
    arguments = parser.parse_args()
    scenario = CAPTURE_SCENARIO if arguments.mode == "capture" else STEP_SCENARIO #Chon kich ban
    if arguments.parse: #Che do du phong: phan tich file chu da luu
        with open(arguments.parse) as capture_file:
            lines = capture_file.readlines()
    else:
        lines = capture(arguments.terminal, arguments.output.replace(".csv", "_raw.txt"), scenario)
    if arguments.mode == "capture":
        captures = [item for item in parse_captures(lines) if item["samples"]] #Bo khoi rong
        if not captures:
            print("No CAPTURE block found")
            return
        save_capture_csv(captures, arguments.output)
        print(f"{len(captures)} captures saved to {arguments.output}")
        results = []
        for item in captures:
            results.extend(analyze_steps(capture_to_rows(item)))
        print_results(results, "us")
    else:
        rows = [row for row in (parse_telemetry(line) for line in lines) if row is not None] #Chi giu dong TELEMETRY hop le
        save_csv(rows, arguments.output)
        print(f"{len(rows)} telemetry lines saved to {arguments.output}")
        print_results(analyze_steps(rows), "ms")


if __name__ == "__main__":
    main()