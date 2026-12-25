#!/usr/bin/env python3
"""Run AOSP Tracker with stage-aware completion messages for staged CI builds."""
import asyncio
import html
import os
import time
from pathlib import Path

from aosp_tracker.monitor import AospMonitor


def stage_aware_build_finished(monitor, session):
    status_file = Path(os.environ.get("ROM_ROOT", "/home/runner/rom")) / "status"
    deadline = time.monotonic() + 12
    status = ""
    while time.monotonic() < deadline:
        try:
            status = status_file.read_text(encoding="utf-8").strip()
        except OSError:
            status = ""
        if status in {"done", "timeout", "failed"}:
            break
        time.sleep(0.25)

    if status not in {"done", "timeout", "failed"}:
        return _original_build_finished(monitor, session)

    stage = html.escape(os.environ.get("STAGE", "?"))
    repo = os.environ.get("GITHUB_REPOSITORY", "")
    run_id = os.environ.get("GITHUB_RUN_ID", "")
    server_url = os.environ.get("GITHUB_SERVER_URL", "https://github.com").rstrip("/")
    run_url = f"{server_url}/{repo}/actions/runs/{run_id}" if repo and run_id else ""

    if status == "timeout":
        text = (
            f"⏳ <b>Build stage {stage} time window ended</b>\n\n"
            "The workflow saved the build output and will continue in the next stage."
        )
    elif status == "done":
        text = (
            f"✅ <b>Compilation finished in stage {stage}</b>\n\n"
            "GitHub Actions is collecting and publishing the ROM."
        )
    else:
        text = (
            f"❌ <b>Build stage {stage} failed</b>\n\n"
            "Open the GitHub Actions run for the compiler error details."
        )

    if run_url:
        text += f'\n\n<a href="{html.escape(run_url, quote=True)}">Open build log</a>'

    chat_id = session.chat_id or session.user_profile.get("chat_id") or monitor.default_chat_id
    if not monitor.telegram or not chat_id:
        return
    try:
        if session.message_id:
            monitor.telegram.edit_message(
                chat_id=chat_id,
                message_id=session.message_id,
                text=text,
                parse_mode="HTML",
                min_interval_seconds=0.0,
            )
        else:
            monitor.telegram.send_message(chat_id=chat_id, text=text, parse_mode="HTML")
    except Exception:
        # Tracker notification failures must not affect ROM compilation.
        pass


_original_build_finished = AospMonitor.handle_build_finished
AospMonitor.handle_build_finished = stage_aware_build_finished


asyncio.run(AospMonitor().run())
