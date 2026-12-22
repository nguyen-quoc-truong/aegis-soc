import csv #Doc file CSV
import sys #Lay ten file tu dong lenh

groups = {} #Cac mau theo tung setpoint
with open(sys.argv[1]) as csv_file:
    for row in csv.DictReader(csv_file):
        if row["state"] == "RUN": #Chi lay luc dang chay
            groups.setdefault(int(row["setpoint"]), []).append((int(row["measured"]), int(row["duty"])))
print("Setpoint  Min  Max  Mean  Duty  Samples")
for setpoint, rows in groups.items():
    rows = rows[-10:] #10 mau cuoi, luc da on dinh
    measured = [row[0] for row in rows]
    duties = [row[1] for row in rows]
    print(setpoint, min(measured), max(measured), round(sum(measured)/len(measured)), round(sum(duties)/len(duties)), len(rows))