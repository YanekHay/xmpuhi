"""python -m bots.thermostat [-v]"""
from bots.common import config
from bots.common.provider import run
from bots.thermostat.bot import Thermostat

if __name__ == "__main__":
    run(lambda: Thermostat(*config.account("thermo")))
