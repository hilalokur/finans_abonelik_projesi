"""Test için minimal SMTP sunucusu: AUTH PLAIN/LOGIN kabul eder, gelen iletileri saklar.
Belirli bir şifrede 535 (giriş hatası), 'reddet@' alıcısında 550 döner."""
import base64, socketserver, threading
GELEN = []
class H(socketserver.StreamRequestHandler):
    def w(self, s): self.wfile.write((s + "\r\n").encode())
    def handle(self):
        self.w("220 sahte ESMTP")
        veri = None; alicilar = []
        while True:
            l = self.rfile.readline()
            if not l: return
            c = l.decode().rstrip("\r\n"); u = c.upper()
            if veri is not None:
                if c == ".":
                    GELEN.append({"to": alicilar, "data": "\n".join(veri)}); veri = None; self.w("250 OK"); continue
                veri.append(c[1:] if c.startswith("..") else c); continue
            if u.startswith("EHLO") or u.startswith("HELO"):
                self.w("250-sahte"); self.w("250 AUTH PLAIN LOGIN")
            elif u.startswith("AUTH PLAIN"):
                parca = c.split(" ", 2)
                cred = base64.b64decode(parca[2]).split(b"\0") if len(parca) > 2 else [b"", b"", b""]
                self.w("535 5.7.8 kotu" if cred[-1] == b"yanlis" else "235 OK")
            elif u.startswith("AUTH LOGIN"):
                self.w("334 VXNlcm5hbWU6"); self.rfile.readline(); self.w("334 UGFzc3dvcmQ6")
                p = base64.b64decode(self.rfile.readline().strip()); self.w("535 kotu" if p == b"yanlis" else "235 OK")
            elif u.startswith("MAIL FROM"): alicilar = []; self.w("250 OK")
            elif u.startswith("RCPT TO"):
                if "reddet@" in c.lower(): self.w("550 5.1.1 boyle bir kullanici yok")
                else: alicilar.append(c); self.w("250 OK")
            elif u == "DATA": veri = []; self.w("354 devam")
            elif u == "QUIT": self.w("221 hosca kal"); return
            else: self.w("250 OK")
def baslat(port=0):
    s = socketserver.ThreadingTCPServer(("127.0.0.1", port), H); s.daemon_threads = True
    threading.Thread(target=s.serve_forever, daemon=True).start(); return s
