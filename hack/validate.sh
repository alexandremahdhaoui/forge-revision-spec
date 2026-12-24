#!/bin/sh

# Copyright 2026 Alexandre Mahdhaoui
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

set -eu

exec uv run --quiet --with jsonschema --with pyyaml python3 - "$@" <<'PY'
import json
import sys

import yaml
from jsonschema import Draft202012Validator

spec = yaml.safe_load(open("spec/revision.v1.yaml"))
schemas = spec["components"]["schemas"]
cases = json.load(open("testdata/cases.json"))

failures = []


def inline(node, seen=()):
    if isinstance(node, dict):
        ref = node.get("$ref", "")

        if ref.startswith("#/components/schemas/"):
            name = ref.rsplit("/", 1)[1]

            if name in seen:
                return {"type": "object"}

            return inline(schemas[name], seen + (name,))

        return {k: inline(v, seen) for k, v in node.items()}

    if isinstance(node, list):
        return [inline(v, seen) for v in node]

    return node


def errors_for(schema_name, doc):
    if schema_name not in schemas:
        failures.append("no schema named %s" % schema_name)

        return []

    return list(Draft202012Validator(inline(schemas[schema_name])).iter_errors(doc))


for case in cases["schema"]["valid"]:
    errs = errors_for(case["schema"], case["doc"])

    if errs:
        failures.append("schema/valid/%s must pass %s but got: %s"
                        % (case["case"], case["schema"], errs[0].message))

for case in cases["schema"]["invalid"]:
    if not errors_for(case["schema"], case["doc"]):
        failures.append("schema/invalid/%s must fail %s and did not"
                        % (case["case"], case["schema"]))


def semantic_errors(doc):
    """Rules a schema cannot express, because each one spans two fields.

    Encoding these in the schema is how a schema grows a rule it should not
    have, so they live here and the vectors assert they fail here only.
    """
    out = []

    repos = doc.get("repos") or {}
    dirty = doc.get("dirty")

    if dirty is None:
        return out

    for name in dirty:
        if name not in repos:
            out.append("dirty names a repo the revision does not hold")
            break

    if list(dirty) != sorted(dirty):
        out.append("dirty is not sorted")

    if len(set(dirty)) != len(dirty):
        out.append("dirty repeats a repo")

    suffixed = str(doc.get("id", "")).endswith("-dirty")

    if dirty and not suffixed:
        out.append("a revision with dirty repos must carry the -dirty suffix")

    if not dirty and suffixed:
        out.append("a revision with no dirty repos must not carry the -dirty suffix")

    return out


# Both halves. A semantic vector must pass the schema, and must fail here.
for case in cases["schema"].get("semantic", []):
    errs = errors_for(case["schema"], case["doc"])

    if errs:
        failures.append("schema/semantic/%s must PASS the schema and did not: %s"
                        % (case["case"], errs[0].message))

    reasons = semantic_errors(case["doc"])

    if case["error"] not in reasons:
        failures.append("schema/semantic/%s must fail the validator with %r, got %r"
                        % (case["case"], case["error"], reasons))

# A vector that is meant to be valid must be clean on both halves too.
for case in cases["schema"]["valid"]:
    reasons = semantic_errors(case["doc"])

    if reasons:
        failures.append("schema/valid/%s must satisfy the validator too, got %r"
                        % (case["case"], reasons))

tools = {"get", "put", "list"}

for case in cases["transport"]:
    if not case["ops"]:
        failures.append("transport/%s has no ops" % case["case"])

    for i, op in enumerate(case["ops"]):
        if op["tool"] not in tools:
            failures.append("transport/%s op %d uses unknown tool %s"
                            % (case["case"], i, op["tool"]))

        if "want" in op and "wantError" in op:
            failures.append("transport/%s op %d wants both a result and an error"
                            % (case["case"], i))

for f in failures:
    print("FAIL " + f, file=sys.stderr)

print("checked %d schema vectors and %d transport cases over %d operations" % (
    len(cases["schema"]["valid"])
    + len(cases["schema"]["invalid"])
    + len(cases["schema"].get("semantic", [])),
    len(cases["transport"]),
    sum(len(c["ops"]) for c in cases["transport"]),
))

if failures:
    sys.exit(1)

print("the schema and the vectors agree")
PY
