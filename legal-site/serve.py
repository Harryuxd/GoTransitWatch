#!/usr/bin/env python3
"""
Simple local development server for legal-site.
Handles clean URLs (e.g. /privacy -> privacy.html, /terms -> terms.html)
matching Vercel's cleanUrls behavior.
"""
import http.server
import socketserver
import os
import sys

PORT = 4321
DIRECTORY = os.path.dirname(os.path.abspath(__file__))

class CleanURLHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=DIRECTORY, **kwargs)

    def do_GET(self):
        # Clean URL mapping for local development
        path = self.path.split('?')[0].split('#')[0]
        if path == '/privacy' or path == '/privacy/':
            self.path = '/privacy.html'
        elif path == '/terms' or path == '/terms/':
            self.path = '/terms.html'
        elif path == '/' or path == '':
            self.path = '/index.html'
        return super().do_GET()

if __name__ == '__main__':
    socketserver.TCPServer.allow_reuse_address = True
    with socketserver.TCPServer(("", PORT), CleanURLHandler) as httpd:
        print(f"Serving {DIRECTORY} on http://localhost:{PORT}")
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            pass
