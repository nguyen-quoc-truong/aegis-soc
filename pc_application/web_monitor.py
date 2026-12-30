import argparse #Doc tham so dong lenh
import json #Goi du lieu gui cho trinh duyet
import os #Tim file web_monitor.html
import queue #Hang doi giua cac luong
import re #Kiem tra lenh nhan tu trinh duyet
import secrets #Tao ma dieu khien ngau nhien
import socket #Tim dia chi cua may tinh trong mang
import threading #Luong doc du lieu rieng
import time #Cho lenh STOP kip gui
from collections import deque #Giu cac dong gan nhat
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer #May chu web co san cua Python

from aegis_monitor import DEFAULT_TERMINAL, ReplayConnection, TerminalConnection #Dung chung ket noi voi ung dung

PAGE_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "web_monitor.html") #Trang web
HISTORY_MESSAGES = 600 #So tin giu lai de trang moi mo khong bi trong
VIEWER_QUEUE_SIZE = 2000 #Trinh duyet cham hon muc nay thi bi ngat
HEARTBEAT_SECONDS = 5 #Khong co du lieu thi van gui 1 dong de biet trinh duyet con mo khong
WRONG_CODE_DELAY_SECONDS = 1 #Lam cham viec do ma
COMMAND_PATTERN = re.compile(r"(RUN|STOP|CLEAR|SET|MOTOR|MONITOR|MODE|CURRENT|CLAP|OPEN)(,\d{1,5})?") #Chi cho phep cac lenh nay, toi da 1 so
FREE_COMMANDS = ["STOP"] #Ai cung dung duoc, khong can ma


def parse_line(line): #Doi 1 dong cua giao thuc thanh tu dien, tra ve None neu trang web khong can
    fields = line.split(",")
    try:
        if fields[0] == "TELEMETRY" and len(fields) == 7:
            return {"type": "telemetry", "time": int(fields[1]), "setpoint": int(fields[2]), "measured": int(fields[3]), "duty": int(fields[4]), "state": fields[5], "fault": fields[6]}
        if fields[0] == "MONITOR" and len(fields) == 5:
            return {"type": "monitor", "time": int(fields[1]), "motor": int(fields[2]), "current": int(fields[3]), "sound": int(fields[4])}
    except ValueError: #Dong bi loi giua chung
        return None
    if fields[0] in ("INFO", "OK", "ERROR", "FAULT") or line.startswith("REPLAY"):
        return {"type": "message", "text": line}
    return None


class Board: #Doc du lieu tu board va phat cho moi trinh duyet dang mo
    def __init__(self, terminal_path, replay_path):
        self.lines = queue.Queue() #Cac dong nhan tu board
        self.history = deque(maxlen=HISTORY_MESSAGES)
        self.viewers = [] #Moi trinh duyet 1 hang doi
        self.lock = threading.Lock() #Nhieu luong cung dung viewers va history
        self.connection = ReplayConnection(replay_path, self.lines) if replay_path else TerminalConnection(terminal_path, self.lines)
        threading.Thread(target=self.distribute, daemon=True).start()

    def distribute(self): #Chay o luong rieng: lay tung dong, doi sang JSON, phat di
        while True:
            line = self.lines.get()
            message = {"type": "closed"} if line is None else parse_line(line)
            if message is None:
                continue
            text = json.dumps(message)
            with self.lock:
                self.history.append(text)
                for viewer in list(self.viewers):
                    try:
                        viewer.put_nowait(text)
                    except queue.Full: #Trinh duyet qua cham
                        self.viewers.remove(viewer)
            if line is None:
                print("The board connection is closed")
                return

    def add_viewer(self): #Trinh duyet moi: nhan truoc cac tin gan nhat
        viewer = queue.Queue(maxsize=VIEWER_QUEUE_SIZE)
        with self.lock:
            for text in self.history:
                viewer.put_nowait(text)
            self.viewers.append(viewer)
        return viewer

    def remove_viewer(self, viewer):
        with self.lock:
            if viewer in self.viewers:
                self.viewers.remove(viewer)

    def send(self, command): #Nhieu trinh duyet co the gui cung luc, moi lan chi ghi 1 lenh
        with self.lock:
            self.connection.send(command)

    def close(self): #Luon dung dong co truoc khi thoat
        self.send("STOP")
        time.sleep(0.5)
        self.connection.close()


class RequestHandler(BaseHTTPRequestHandler): #Tra loi tung yeu cau cua trinh duyet
    def do_GET(self):
        if self.path == "/": #Trang web
            with open(PAGE_PATH, "rb") as page_file:
                self.reply(200, "text/html; charset=utf-8", page_file.read())
        elif self.path == "/events": #Luong du lieu lien tuc
            self.stream_events()
        else:
            self.reply(404, "text/plain", b"Not found")

    def do_POST(self): #Trinh duyet gui 1 lenh: {"command": "SET,1650", "code": "123456"}
        try:
            request = json.loads(self.rfile.read(min(1000, int(self.headers.get("Content-Length", 0)))))
            command, code = str(request["command"]), str(request.get("code", ""))
        except (ValueError, KeyError, TypeError): #Khong dung dinh dang
            self.reply(400, "text/plain", b"Bad request")
            return
        if self.path != "/command" or not COMMAND_PATTERN.fullmatch(command):
            self.reply(400, "text/plain", b"Command not allowed")
            return
        if command not in FREE_COMMANDS and not secrets.compare_digest(code.encode(), self.server.code.encode()):
            time.sleep(WRONG_CODE_DELAY_SECONDS)
            self.reply(403, "text/plain", b"Wrong control code")
            return
        self.server.board.send(command)
        self.reply(200, "text/plain", b"Sent")

    def reply(self, status, content_type, body):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def stream_events(self): #Server-Sent Events: 1 ket noi mo mai, moi tin la 1 dong data
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        viewer = self.server.board.add_viewer()
        try:
            while True:
                try:
                    self.wfile.write(f"data: {viewer.get(timeout=HEARTBEAT_SECONDS)}\n\n".encode())
                except queue.Empty: #Khong co tin moi: gui dong ghi chu
                    self.wfile.write(b": waiting\n\n")
                self.wfile.flush()
        except OSError: #Trinh duyet da dong
            pass
        finally:
            self.server.board.remove_viewer(viewer)

    def log_message(self, text, *arguments): #Khong in tung yeu cau ra man hinh
        pass


def find_address(): #Dia chi cua may tinh trong mang WiFi
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        try:
            probe.connect(("192.0.2.1", 80)) #UDP: khong gui goi nao, chi de he dieu hanh chon card mang
            return probe.getsockname()[0]
        except OSError: #Khong co mang
            return "localhost"


def main(): #Chuong trinh chinh
    parser = argparse.ArgumentParser(description="Show the AEGIS board on a web page for every device on the same network")
    parser.add_argument("--terminal", default=DEFAULT_TERMINAL, help="path of nios2-terminal")
    parser.add_argument("--replay", help="play a recorded session file instead of using the board")
    parser.add_argument("--port", type=int, default=8000, help="port of the web server")
    arguments = parser.parse_args()
    server = ThreadingHTTPServer(("", arguments.port), RequestHandler)
    server.daemon_threads = True #Khong cho cac trinh duyet dang mo khi thoat
    server.board = Board(arguments.terminal, arguments.replay)
    server.code = f"{secrets.randbelow(1000000):06d}" #Ma moi moi lan chay
    print(f"On this computer: http://localhost:{arguments.port}")
    print(f"On a phone in the same network: http://{find_address()}:{arguments.port}")
    print(f"Control code: {server.code}")
    print("Press Ctrl+C to stop")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.board.close()


if __name__ == "__main__":
    main()
