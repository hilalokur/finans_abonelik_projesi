"""Test için Gmail benzeri SMTP sunucusu (587 davranışı):
şifrelemeden önce EHLO yanıtında AUTH YOK, yalnızca STARTTLS var; STARTTLS'ten sonra
AUTH listelenir. Gelen komutların sırası KOMUTLAR listesinde tutulur.
Sertifika testte üretilir (openssl ile kendi imzalı)."""
import base64, socketserver, ssl

KOMUTLAR, GELEN = [], []
SERTIFIKA = {"cert": None, "key": None}


class H(socketserver.StreamRequestHandler):
    def _w(self, s):
        self.wfile.write((s + "\r\n").encode()); self.wfile.flush()

    def handle(self):
        tls = False
        self._w("220 sahte-gmail ESMTP")
        while True:
            line = self.rfile.readline()
            if not line:
                return
            u = line.decode(errors="ignore").strip()
            KOMUTLAR.append(u.split(" ")[0].upper() if not u.upper().startswith("AUTH") else "AUTH")
            U = u.upper()
            if U.startswith("EHLO") or U.startswith("HELO"):
                if tls:
                    self._w("250-sahte-gmail"); self._w("250 AUTH LOGIN PLAIN")
                else:
                    self._w("250-sahte-gmail"); self._w("250 STARTTLS")
            elif U == "STARTTLS":
                self._w("220 2.0.0 Ready to start TLS")
                ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
                ctx.load_cert_chain(SERTIFIKA["cert"], SERTIFIKA["key"])
                self.connection = ctx.wrap_socket(self.connection, server_side=True)
                self.rfile = self.connection.makefile("rb"); self.wfile = self.connection.makefile("wb")
                tls = True
            elif U.startswith("AUTH"):
                if not tls:
                    self._w("530 5.7.0 Must issue a STARTTLS command first"); continue
                parcalar = u.split(" ")
                if parcalar[1].upper() == "PLAIN":
                    veri = parcalar[2] if len(parcalar) > 2 else None
                    if veri is None:
                        self._w("334 "); veri = self.rfile.readline().decode().strip()
                    sifre = base64.b64decode(veri).split(b"\0")[-1].decode()
                else:
                    self._w("334 VXNlcm5hbWU6"); self.rfile.readline()
                    self._w("334 UGFzc3dvcmQ6"); sifre = base64.b64decode(self.rfile.readline().strip()).decode()
                if sifre == "abcdefghijklmnop":
                    self._w("235 2.7.0 Accepted")
                else:
                    self._w("535 5.7.8 Username and Password not accepted")
            elif U.startswith("MAIL"):
                self._w("250 OK"); GELEN.append({"to": []})
            elif U.startswith("RCPT"):
                GELEN[-1]["to"].append(u); self._w("250 OK")
            elif U == "DATA":
                self._w("354 go")
                govde = []
                while True:
                    l = self.rfile.readline()
                    if l in (b".\r\n", b".\n", b""):
                        break
                    govde.append(l)
                GELEN[-1]["govde"] = b"".join(govde).decode(errors="ignore")
                self._w("250 queued")
            elif U == "QUIT":
                self._w("221 bye"); return
            else:
                self._w("250 OK")


def baslat(cert, key):
    SERTIFIKA.update(cert=cert, key=key)
    s = socketserver.ThreadingTCPServer(("127.0.0.1", 0), H); s.daemon_threads = True
    import threading
    threading.Thread(target=s.serve_forever, daemon=True).start()
    return s
