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

# The types are generated from the schema. A hand edit here is a second source
# of truth for a contract two tools read, so it must not survive a build.

oapi-codegen -config hack/oapi-types.yaml spec/revision.v1.yaml

if ! git diff --quiet -- pkg/revisiontypes; then
    echo "the generated types are stale. run the build." >&2
    git --no-pager diff --stat -- pkg/revisiontypes >&2
    exit 1
fi

if ! head -3 pkg/revisiontypes/zz_generated.types.go | grep -q "DO NOT EDIT"; then
    echo "the generated types carry no DO NOT EDIT header" >&2
    exit 1
fi

echo "the Go types match the schema they come from"
