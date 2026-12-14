"""python -m bots.poll [-v]"""
from bots.common import config
from bots.common.provider import run
from bots.poll.bot import Poll

if __name__ == "__main__":
    run(lambda: Poll(*config.account("poll")))
