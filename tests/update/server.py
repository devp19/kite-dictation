"""GitHub's releases in small: "latest" leads on to the newest tag, and the files lie under download/. Usage: server.py folder"""
import http.server, os, sys

os.chdir(sys.argv[1])


class Releases(http.server.SimpleHTTPRequestHandler):
    def do_HEAD(self):
        tag = open("tag").read().strip()
        self.send_response(302 if self.path == "/latest" else 200)
        if self.path == "/latest":
            self.send_header("Location", f"/tag/{tag}")
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *_):
        pass


server = http.server.HTTPServer(("127.0.0.1", 0), Releases)
open("port", "w").write(str(server.server_port))
server.serve_forever()
