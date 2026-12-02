"""Tag and keyword router for the LiteLLM proxy. Lives next to config.yaml."""
import json
import os
import pathlib
import re
import time

from litellm.integrations.custom_logger import CustomLogger

ROOT = pathlib.Path(__file__).parent
TIERS = ["local", "mid", "strong", "top"]
DEFAULT_TIER = "mid"
LOCAL_SUPPORTS_TOOLS = True  # set True after the agent test passes (section 9)
LOCAL_MAX_TOKENS = 40000      # longer prompts skip the local model

ALIASES = {"local": "local", "l": "local", "mid": "mid", "ds": "mid", "deepseek": "mid",
           "strong": "strong", "s": "strong", "sonnet": "strong", "top": "top", "opus": "top"}
PHASES = {"spec": "strong", "plan": "strong", "tasks": "strong", "review": "strong",
          "fix": "mid", "impl": "local", "test": "local", "docs": "local"}
STRONG_WORDS = r"\b(architect\w*|design\w*|security|concurren\w*|race condition|migration|intermittent|performance)\b"
LOCAL_WORDS = r"\b(rename|typo|docstrings?|boilerplate|format(ting)?|lint(ing)?|unit tests?|scaffold\w*)\b"
KNOWN = "|".join(sorted(list(ALIASES) + list(PHASES), key=len, reverse=True))
TAG = re.compile(r"(?<![\w!~])[!~](" + KNOWN + r")\b")
TIER_LINE = re.compile(r"(?mi)^\s*-?\s*tier:\s*(local|mid|strong|top)\b")
REQUEST = re.compile(r"<userRequest>(.*?)</userRequest>", re.S)


def _text(content):
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(p.get("text", "") for p in content if isinstance(p, dict))
    return ""


def _strip(msg):
    c = msg.get("content")
    if isinstance(c, str):
        msg["content"] = TAG.sub("", c)
    elif isinstance(c, list):
        for p in c:
            if isinstance(p, dict) and isinstance(p.get("text"), str):
                p["text"] = TAG.sub("", p["text"])


def _cap():
    try:
        v = (ROOT / "max_tier.txt").read_text().strip()
        return v if v in TIERS else "top"
    except OSError:
        return "top"

STICKY_SECONDS = 600
STICKY_FILE = ROOT / "sticky_tier.json"


def _sticky_get():
    try:
        d = json.loads(STICKY_FILE.read_text())
        if time.time() - d["t"] < STICKY_SECONDS and d["tier"] in TIERS:
            return d["tier"]
    except (OSError, ValueError, KeyError):
        pass
    return None


def _sticky_set(tier):
    try:
        STICKY_FILE.write_text(json.dumps({"tier": tier, "t": time.time()}))
    except OSError:
        pass


def decide(data):
    msgs = data.get("messages", [])
    users = [m for m in msgs if m.get("role") == "user"]
    text = _text(users[-1].get("content")) if users else ""
    m = REQUEST.search(text)
    core = (m.group(1) if m else text[-800:]).lower()
    explicit = phase = None
    for t in TAG.findall(text.lower()):
        if t in ALIASES:
            explicit = ALIASES[t]
        else:
            phase = PHASES[t]
    tier_lines = set(x.lower() for x in TIER_LINE.findall(text))
    if explicit:
        _sticky_set(explicit)
    tier, why = DEFAULT_TIER, "default"
    if explicit:
        tier, why = explicit, "tag"
    elif not phase and _sticky_get():
        tier, why = _sticky_get(), "sticky"
        _sticky_set(tier)
    elif len(tier_lines) == 1:
        tier, why = tier_lines.pop(), "tier line"
    elif phase:
        tier, why = phase, "phase tag"
    elif re.search(STRONG_WORDS, core):
        tier, why = "strong", "keyword"
    elif re.search(LOCAL_WORDS, core):
        tier, why = "local", "keyword"

    if tier == "local":
        if data.get("tools") and not LOCAL_SUPPORTS_TOOLS:
            tier, why = "mid", why + " +agent->mid"
        elif len(json.dumps(msgs)) // 4 > LOCAL_MAX_TOKENS:
            tier, why = "mid", why + " +long->mid"
    cap = _cap()
    if TIERS.index(tier) > TIERS.index(cap):
        tier, why = cap, why + " +cap " + cap
    return tier, why


class TagRouter(CustomLogger):
    async def async_pre_call_hook(self, user_api_key_dict, cache, data, call_type):
        if data.get("model") != "auto":
            return data
        tier, why = decide(data)
        for msg in reversed(data.get("messages", [])):
            if msg.get("role") == "user":
                _strip(msg)
                break
        data["model"] = tier
        with open(ROOT / "router.log", "a", encoding="utf-8") as f:
            f.write(f"{time.strftime('%H:%M:%S')} auto -> {tier} ({why})\n")
            if os.environ.get("ROUTER_DEBUG"):
                for msg in data.get("messages", [])[-4:]:
                    f.write(f"    {msg.get('role')}: {_text(msg.get('content'))[:150]!r}\n")
        return data


proxy_handler_instance = TagRouter()

