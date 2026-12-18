"""临时只读演示站，只绑定本机，子进程退出即关闭。"""
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from functools import partial
import subprocess
import threading

# Chrome 首屏并发读取脚本和样式，扩大本机监听队列以免测试服务器丢连接。
ThreadingHTTPServer.request_queue_size=64
with ThreadingHTTPServer(('127.0.0.1',0),partial(SimpleHTTPRequestHandler,directory='dist/demo')) as web:
    threading.Thread(target=web.serve_forever,daemon=True).start()
    try:
        for test in ('browser-desk','review-demo','browser-coverage'):
            subprocess.run(['node','tests/'+test+'.cjs',f'http://127.0.0.1:{web.server_port}/'],check=True)
    finally:
        web.shutdown()
