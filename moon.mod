name = "pangbit/moonipmi"

version = "0.2.0"

readme = "README.md"

repository = "https://github.com/pangbit/moonipmi"

license = "Apache-2.0"

keywords = [ "ipmi", "rmcp", "bmc", "network" ]

preferred_target = "native"

description = "Experimental IPMI 2.0 RMCP+ client with typed reads and chassis power controls for MoonBit native"

import {
  "moonbitlang/async@0.22.1",
}

options(
  "--moonbit-unstable-prebuild": "build.py",
)
