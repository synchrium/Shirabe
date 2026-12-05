# Shirabe

**A Mac cleaner that answers "Is this safe to delete?" one item at a time.**

[日本語](README.ja.md)

> **Beta.** I use it on my own Mac every day and keep improving it. If something shows up that Shirabe can't explain, or an explanation is wrong, please tell me in [Issues](https://github.com/synchrium/Shirabe/issues).

Your Mac is running out of space. You look through "Caches", "Library", "DerivedData"… but **you can't tell what's safe to delete**. You're afraid of breaking something, so you leave it all alone.
Shirabe is a cleaner for exactly that. It lists things that look safe to remove, each with **what it is** and **what happens if you remove it**.

<p align="center"><img src="docs/images/main-en.png" width="820" alt="Shirabe: sizes by place on the left, a list of removable items in the middle (Safe to delete, Unsure, Keep), and an explanation with clues on the right"></p>

The name **Shirabe** comes from the Japanese *shirabe* (調べ), "looking into something". It's a tool for looking before you delete.

## Features

- **Explains each item** — "What is this?" and "What happens if I remove it?" for every entry
- **Three kinds** — **Safe to delete** (checked at first), **Unsure** (with the reason, not checked), and **Keep** (can't be checked)
- **Clues** — how many files and of what kind, when it was last used, whether anything looks like settings, history, or sign-in data, and the biggest things inside
- **By place** — app caches, logs, Xcode build folders, developer tools (npm, Homebrew, ~/.cache, …), leftovers of deleted apps, large, easily forgotten items (virtual machines, iPhone backups, …), drivers and background parts, large downloads, and the Trash
- **Moves to the Trash** — nothing is deleted outright. Caches of apps that are running are skipped
- **History and Put Back** (⌘Y) — what went to the Trash, when, and from where, and you can put it back
- **Remembers your checks** — checks you add or remove stay after a rescan. If you get lost, click "Recommended"
- **Ask AI** (⌥⌘J) — ask an AI (Claude Code) about the selected item, right inside the app. The AI only looks, only inside the selected item, and never deletes anything ([more](#ask-ai))
- **Look into it more** — "Copy a question for AI" to ask another AI, or "Search the web"
- **Free space on this Mac**, always in the lower left
- Japanese and English, light and dark, text size

<p align="center"><img src="docs/images/developer-en.png" width="820" alt="The Developer Tools place: the npm cache and Homebrew downloads are Safe to delete; the Docker virtual disk is Unsure, with what you would lose"></p>

## Tidy up, and put it back

Move what you checked to the Trash. The free space at the bottom left goes up right away.

<p align="center"><img src="docs/images/trash-en.gif" width="820" alt="After reading about Google Chrome, the 7 checked items go to the Trash, All Tidied Up appears, and free space grows from 81.28 GB to 97.71 GB"></p>

Changed your mind? Put it back from History, to where it was.

<p align="center"><img src="docs/images/restore-en.gif" width="820" alt="In the History window, choosing Spotify and clicking Put Back returns it to the list"></p>

## Ask AI

> **Whether to use AI is up to you.** Ask AI is an optional feature that runs only when you click it. If you don't use it, Shirabe stays offline as always and sends nothing.

Even when an item says "Safe to delete", you may still feel unsure. Click **Ask AI** and a panel opens at the bottom, where you can **ask an AI about the selected item right away**. No need to open Terminal or another app.

- Ask in plain words: "What is this? Is it safe to remove?", "What's the biggest thing inside?", "What's the safest way to remove it?"
- **Keep asking** about whatever the answer makes you wonder. For example: "Are these images from articles I've read?" — the AI looks inside and answers "Probably, but it may also include images fetched ahead of time"
- Shirabe hands the AI what it found (what it is, the verdict, the clues, the biggest things inside). If needed, the AI looks inside the folder and answers **for what is actually on your Mac**
- To remove something, check it and move it to the Trash yourself, as usual (you can put it back from History)

### What the AI can and can't do

What matters most in Ask AI is that **the AI can't do more than it should**. This isn't just a polite request to the AI — it's **enforced** with Claude Code's permission rules.

| | |
|---|---|
| ✅ Can | **Read, find and search** files inside the selected item; **search** the web |
| 🚫 Can't | Delete, move, change files, or run commands (it isn't given those tools) |
| 🚫 Can't | Read anything **outside** the selected item (your documents, other apps' data, etc. are refused) |
| 🚫 Can't | Read places for keys, passwords and sign-ins (`~/.ssh`, Keychains, cookies, etc.) — refused even inside the selected item |
| 🚫 Can't | Open web pages (it only sees search results, so it can't send what it read to an outside site) |

Even if a file or a web page contains text that tries to give the AI instructions, none of the "Can't" above changes.

Ask AI works with **Claude Code only**. To ask another AI, use "Copy a question for AI" and paste it into the AI you usually use (it can't see inside your Mac, so its answer will be more general).

<p align="center"><img src="docs/images/ai-en.png" width="820" alt="Ask AI: asking whether the Google Chrome cache is safe to remove and whether the images inside are from visited pages"></p>

### What you need

[Claude Code](https://code.claude.com/docs/en/setup) on this Mac, signed in with your Claude account (Pro, Max, etc.). **No API key needed.**
If it isn't installed, the panel shows how to set it up (one line to copy and paste, and how to sign in).

### What is sent

**Only when you choose to use Ask AI**, **your question, what Shirabe found about that item, and the contents of files the AI reads (only from inside the selected item)** are sent to Anthropic through your Claude Code. They are handled as when you use Claude normally, under the terms of the account you're signed in with. If you don't use it, nothing is sent.

## What matters most

- **Nothing you don't understand** — when Shirabe isn't sure, it says "Unsure" and tells you why. Drivers and places that need an administrator password are never removed by Shirabe (it points you to the owning app or its uninstaller)
- **The Trash, not delete** — until you empty the Trash, you can always put things back
- **No data collected** — Shirabe itself never connects to the internet and never sends what it finds to the author or any server. The only thing that leaves your Mac is what you choose to pass to Claude Code when you use Ask AI ("Search the web" just opens your browser)

## Requirements

macOS 14 Sonoma or later (Apple silicon or Intel)

## Install

1. Download `Shirabe-x.y.zip` from the [Releases page](https://github.com/synchrium/Shirabe/releases) (the top one is the latest).
2. Double-click the zip to get `Shirabe.app`, and **drag it to the Applications folder in Finder**.

### The first time you open it

Shirabe is free and isn't notarized by Apple (which requires the paid Apple Developer Program),
so macOS asks you to confirm the first time you open it.

1. Double-click Shirabe in the Applications folder. If you see **"Shirabe" Not Opened**, click **Done**.
   (Don't click Move to Trash.)
2. Open **System Settings → Privacy & Security** and scroll down to **Security**.
3. Next to **"Shirabe" was blocked to protect your Mac.**, click **Open Anyway**.
4. When asked **Open "Shirabe"?**, click **Open Anyway** and enter your Mac's user name and password.

After that, it opens normally.

### To look inside the Trash

To see what's in the Trash, turn on Shirabe in **System Settings → Privacy & Security → Full Disk Access**, then click "Rescan". Everything else works without it.

## License

[MIT License](LICENSE)

© 2026 synchrium
