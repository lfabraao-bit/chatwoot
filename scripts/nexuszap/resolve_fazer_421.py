"""Resolve the four reviewed conflicts for the pinned NexusZap 4.21.0 update."""
from pathlib import Path
import re
import subprocess

TARGET = "bef15c474b25acb7c1f3f4a04c3e86fc37113ffd"
EXPECTED = {
    "app/controllers/public/api/v1/inboxes_controller.rb",
    "app/javascript/dashboard/components-next/sidebar/Sidebar.vue",
    "app/listeners/webhook_listener.rb",
    "app/models/inbox.rb",
}
actual = set(subprocess.check_output(
    ["git", "diff", "--name-only", "--diff-filter=U"], text=True
).splitlines())
if actual != EXPECTED:
    raise SystemExit(f"Unexpected conflict set: {sorted(actual)}")

pattern = re.compile(
    r"^<<<<<<< HEAD\n(.*?)^=======\n(.*?)^>>>>>>> " + TARGET + r"\n",
    re.MULTILINE | re.DOTALL,
)
resolved = {}
for name in sorted(EXPECTED):
    source = Path(name).read_text()
    matches = list(pattern.finditer(source))
    if len(matches) != 1:
        raise SystemExit(f"Expected one reviewed conflict in {name}")
    ours, theirs = matches[0].groups()
    if name.endswith("inboxes_controller.rb"):
        assert "ensure_commercial_plan_allows_api" in ours
        assert "client_api_channel(params[:id])" in theirs
        replacement = theirs + "    ensure_commercial_plan_allows_api\n"
    elif name.endswith("Sidebar.vue"):
        assert "const isNexusZapCompactNav = computed(" in ours
        assert "const showChangelog = computed(" in theirs
        replacement = ours + ");\n" + theirs
    elif name.endswith("webhook_listener.rb"):
        assert "account.commercial_api_and_webhooks_enabled?" in ours
        assert "inbox_id: nil" in theirs
        assert theirs.count("account.api_and_webhooks_enabled?") == 1
        replacement = theirs.replace(
            "account.api_and_webhooks_enabled?",
            "account.commercial_api_and_webhooks_enabled?",
        )
    else:
        assert "def ensure_commercial_plan_capacity" in ours
        assert "def keep_whatsapp_groups_system_inbox" in theirs
        replacement = ours + "  end\n\n" + theirs
    merged = source[:matches[0].start()] + replacement + source[matches[0].end():]
    if re.search(r"^(<<<<<<<|=======|>>>>>>>)", merged, re.MULTILINE):
        raise SystemExit(f"Unresolved marker in {name}")
    resolved[name] = merged

for name, content in resolved.items():
    Path(name).write_text(content)
subprocess.run(["git", "add", "--", *sorted(EXPECTED)], check=True)
subprocess.run(["git", "diff", "--cached", "--check"], check=True)
print("All four reviewed conflicts resolved; production untouched.")
