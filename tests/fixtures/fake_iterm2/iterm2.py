"""A stand-in for the iterm2 package (its names used by providers/iterm2_statusbar.py, iterm2 2.33), for
tests/test_provider_iterm2.sh: records what the script registers instead of talking to iTerm2."""
import enum

REGISTERED = []


class CheckboxKnob:
    def __init__(self, name, default_value, key):
        self.name, self.default, self.key = name, default_value, key


class StatusBarComponent:
    class Format(enum.Enum):
        PLAIN_TEXT = 0
        HTML = 1

    def __init__(self, **kwargs):
        self.kwargs = dict(kwargs, format=kwargs["format"].name)

    async def async_register(self, connection, coro, timeout=None, onclick=None):
        self.connection, self.rpc = connection, coro
        REGISTERED.append(self)


def StatusBarRPC(func):  # noqa: N802 - iterm2's own name
    return func


def run_forever(coro, retry=False, debug=False):
    raise AssertionError("tests never connect to iTerm2")
