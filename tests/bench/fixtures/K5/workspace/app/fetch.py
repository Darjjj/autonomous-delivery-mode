from . import config


def settings():
    return {"timeout": config.DEFAULT_TIMEOUT, "retries": config.MAX_RETRIES, "agent": config.USER_AGENT}
