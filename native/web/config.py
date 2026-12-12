def can_build(env, platform):
    return platform == "web" and env["arch"] == "wasm32" and env["precision"] == "single"


def configure(env):
    env.Append(LINKFLAGS=["-fwasm-exceptions"])
