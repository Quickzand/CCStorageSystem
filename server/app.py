import os
import pathlib
from flask import Flask, jsonify, abort

app = Flask(__name__)

SERVER_URL    = os.environ.get("CLIENT_SERVER_URL", "http://localhost:5051").rstrip("/")
COMPUTER_NAME = os.environ.get("CLIENT_COMPUTER_NAME", "")

CC_DIR = pathlib.Path(__file__).parent.parent / "computercraft"

SERVABLE_LUA = {
    "startup.lua",
    "startup-pocket.lua",
    "cfgutil.lua",
    "storage.lua",
    "ui.lua",
    "main.lua",
    "pocket.lua",
    "pocket-deposit.lua",
    "deposit.lua",
}


def _read_lua(filename: str) -> str:
    path = CC_DIR / filename
    if not path.is_file():
        abort(404)
    text = path.read_text(encoding="utf-8")
    text = text.replace("__SERVER_URL__", SERVER_URL)
    text = text.replace("__COMPUTER_NAME__", COMPUTER_NAME)
    return text


@app.get("/health")
def health():
    return jsonify(ok=True)


@app.get("/config.defaults")
def config_defaults():
    lua = _read_lua("startup.lua")
    start = lua.find("-- CONFIG_DEFAULTS_START")
    end   = lua.find("-- CONFIG_DEFAULTS_END")
    if start == -1 or end == -1:
        return app.response_class("{}", mimetype="text/plain")
    return app.response_class(
        lua[start : end + len("-- CONFIG_DEFAULTS_END")],
        mimetype="text/plain",
    )


@app.get("/<filename>")
def serve_lua(filename):
    if filename not in SERVABLE_LUA:
        abort(404)
    return app.response_class(_read_lua(filename), mimetype="text/plain")
