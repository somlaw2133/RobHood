# Robinhood Day Trading Assistant — Project Context

> **Last Updated:** 2026-03-24
> **Owner:** Tobi (oluwatobikareem@gmail.com)
> **Goal:** Average $1,000/day profit from a $25,000 day-trading account
> **Schedule:** Pre-market (8:00 AM ET) + Mid-day (12:00 PM ET)
> **Active MCP:** Trayd (primary — execution + quotes)

---

## Strategy Overview

- **Account Size:** ~$26,000 (meets PDT rule minimum)
- **Daily Target:** $1,000 (4% — aggressive; manage risk accordingly)
- **Risk Per Trade:** Max 1-2% of account ($250-$500) per position
- **Max Position Size:** 40% of account (~$10,000-$10,500) per trade
- **Max Position Size (3x ETFs):** 30% of account (~$7,500) — leveraged products amplify mistakes
- **Max Daily Loss:** -$500 (hard stop — walk away)
- **Position Size:** 2-3 trades open at any time, diversified across sectors
- **Style:** Momentum scalping + gap plays + volume breakouts

### Key Rules

1. Never risk more than 2% on a single trade
2. **Always place ACTUAL stop-loss orders via Trayd MCP** — mental stops don't work
3. Take profits at 2:1 or 3:1 reward-to-risk ratio
4. No trading in the first 5 minutes (let the chaos settle)
5. No revenge trading after a loss
6. If daily loss limit hit (-$500), stop for the day
7. Journal every trade (saved to `logs/YYYY-MM-DD.md`)
8. **No overnight holds** — close all positions by 3:45 PM ET
9. After suggesting a trade, always ask: "Want me to place a stop-loss order?"

### Execution — Run Pipeline Directly

**Do NOT run `scripts/trading-pipeline.ps1` as a subprocess.** Always execute pipeline logic directly in the Claude session using Trayd MCP tools. The script spawns `claude --print` subprocesses without MCP access, giving worse results.

### Entry Timing Windows (Learned from Live Trading)

| Window | Time (ET) | Quality | Notes |
|--------|-----------|---------|-------|
| **Morning Momentum** | 9:35–10:30 AM | BEST | Gaps play out, volume is highest |
| Late Morning | 10:30–11:00 AM | OK | Momentum fading, be selective |
| **Lunch Chop** | 11:00 AM–1:30 PM | AVOID | Low volume, directionless, spreads widen |
| **Power Hour** | 2:00–3:30 PM | GOOD | Second wind, breakouts resolve |
| Close | 3:30–3:45 PM | EXIT ONLY | Close all positions, do not enter new ones |

**If running the mid-day scan at 12 PM:** Recommend setups for power hour entry (2:00 PM+), NOT immediate entry during lunch chop.

### Position Sizing Guide

| Account Size | Max per Trade | Max for 3x ETF | Max Total Exposure |
|-------------|--------------|----------------|-------------------|
| $25,000 | $10,000 (40%) | $7,500 (30%) | $20,000 (80%) |
| $26,000 | $10,400 (40%) | $7,800 (30%) | $20,800 (80%) |

**What worked (Day 1):** 2-3 diversified picks at ~$10K each (IONQ, RIVN, AMD) = +$182
**What failed (Day 2):** One concentrated $20K bet on 3x ETF (SOXL) = -$132

---

## MCP Servers — Recommended Stack

### 1. Trayd MCP (Primary — Execution + Analysis)

- **Repo:** https://github.com/trayders/trayd-mcp
- **What it does:** Full read/write access to Robinhood — quotes, portfolio, order execution
- **Install:**
  ```bash
  claude mcp add --transport http trayd https://mcp.trayd.ai/mcp --scope user
  ```
- **Security:** Requires phone 2FA on every login (Robinhood push notification)
- **Use for:** Placing trades, real-time quotes, order management

### 2. Robinhood MCP — Read Only (Research + Portfolio Monitoring)

- **Repo:** https://github.com/verygoodplugins/robinhood-mcp
- **What it does:** Read-only portfolio data, positions, holdings analysis
- **Install (Claude Desktop config):**
  ```json
  {
    "mcpServers": {
      "robinhood": {
        "command": "uvx",
        "args": ["robinhood-mcp"],
        "env": {
          "ROBINHOOD_USERNAME": "<your-email>",
          "ROBINHOOD_PASSWORD": "<your-password>",
          "ROBINHOOD_TOTP": "<your-totp-secret>"
        }
      }
    }
  }
  ```
- **Use for:** Portfolio snapshots, position tracking, research

### 3. Open Stocks MCP (Multi-Broker + Extended Data)

- **Repo:** https://pypi.org/project/open-stocks-mcp/
- **What it does:** 104 tools across Robinhood (80) + Schwab (24), market data, multi-broker
- **Install:**
  ```bash
  pip install open-stocks-mcp
  ```
- **Install (Claude Desktop config):**
  ```json
  {
    "mcpServers": {
      "open-stocks": {
        "command": "open-stocks-mcp",
        "args": [],
        "env": {
          "ROBINHOOD_USERNAME": "<your-email>",
          "ROBINHOOD_PASSWORD": "<your-password>",
          "ROBINHOOD_TOTP": "<your-totp-secret>"
        }
      }
    }
  }
  ```
- **Use for:** Extended market data, cross-broker analysis, comprehensive stock screening

### 4. Robinhood Chrome MCP (Browser-Based Fallback)

- **Repo:** https://github.com/jackzhao98/robinhood-mcp
- **What it does:** Playwright-based Chrome automation for Robinhood web
- **Use for:** Fallback when API-based servers have issues, visual confirmation

---

## Pre-Market Scan Checklist (8:00 AM ET)

1. **Portfolio Check:** Pull positions, P&L, buying power via Trayd MCP
2. **Gap Scanner:** Identify stocks gapping up/down >3% — quote top 15 tickers
3. **Sector Momentum:** Which sectors are leading pre-market? (Check SPY, QQQ, IWM, SOXL)
4. **News Catalyst Check:** Earnings, FDA, contracts, upgrades/downgrades
5. **Key Levels:** For top 3-5 setups, define entry, stop, target 1 (2:1), target 2 (3:1)
6. **Position Sizing:** Calculate exact share counts within 40% max per trade
7. **Output:** Recommend top 2-3 trades with stop-loss orders ready to place
8. **Timing:** Flag if entries should wait for open (9:35 AM) or power hour (2:00 PM)

## Mid-Day Review Checklist (12:00 PM ET)

1. **P&L Check:** Where do we stand vs. $1,000 daily target?
2. **Open Positions:** Current price vs entry, adjust trailing stops, take partials at targets
3. **Stop Check:** Are ACTUAL stop orders placed? If not, place them NOW
4. **New Setups:** Identify power hour plays (2:00-3:30 PM) — do NOT enter during lunch chop
5. **Risk Assessment:** Are we within -$500 daily loss limit?
6. **Market Breadth:** SPY, QQQ, IWM direction + sector rotation check
7. **Exit Plan:** Confirm 3:45 PM hard exit for all day trades

## End-of-Day Checklist (3:45–4:00 PM ET)

1. **Close all day trade positions** — no exceptions
2. **Log trades** to `logs/YYYY-MM-DD.md` with entry, exit, P&L, lessons
3. **Grade the day** (A through F) based on execution, not just P&L
4. **After-hours scan** — note any AH movers for next-day watchlist

---

## Technical Indicators We Track

| Indicator | Setting | Use |
|-----------|---------|-----|
| VWAP | Default | Intraday trend direction |
| EMA 9 | 9-period | Short-term momentum |
| EMA 20 | 20-period | Trend confirmation |
| RSI | 14-period | Overbought/oversold (>70 / <30) |
| MACD | 12,26,9 | Momentum shifts |
| Volume | Relative | Confirm breakouts (2x+ avg) |

---

## Watchlist Categories

### Hot Sectors (Update Weekly)
- AI / Semiconductors (NVDA, AMD, SMCI, ARM, SOXL)
- Quantum Computing (IONQ)
- EV / Clean Energy (TSLA, RIVN)
- Crypto proxies (COIN, MARA, MSTR) — volatile, trade cautiously
- AI Software / Defense (PLTR, META)
- Fintech (SOFI)

### Core Scan Tickers (Daily Baseline)
> SPY, QQQ, IWM, SOXL, NVDA, AMD, TSLA, PLTR, IONQ, SMCI, RIVN, META, COIN, MARA, ARM, SOFI, AAPL

### Earnings Calendar
> _Check weekly — avoid holding through earnings unless intentional_

---

## Data Sources for Analysis

- **Finviz:** Screener + heat maps (https://finviz.com)
- **TradingView:** Charts + community ideas (https://tradingview.com)
- **Benzinga:** Real-time news + pre-market movers
- **SEC EDGAR:** Insider transactions + filings
- **Unusual Whales:** Options flow + dark pool data
- **StockTwits / Reddit r/wallstreetbets:** Sentiment (use cautiously)

---

## File Structure

```
Robinhood/
├── CLAUDE.md                 # This file — project context + strategy
├── scripts/
│   └── trading-pipeline.ps1  # Pipeline logic (reference only — run via MCP in-session)
├── logs/
│   └── YYYY-MM-DD.md         # Daily trade journal (entry, exit, P&L, lessons, grade)
├── watchlists/
│   └── current.json          # Active watchlist (auto-updated)
└── reports/
    └── weekly-summary.md     # Weekly P&L and performance review
```

---

## Performance Log

| Date | P&L | Cumulative | Grade | Key Lesson |
|------|-----|-----------|-------|------------|
| 2026-03-23 | +$182 | +$182 | B | Good diversified picks (IONQ, RIVN, AMD). Missed PLTR (+6.7%) |
| 2026-03-24 | -$163 | +$19 | C- | Oversized SOXL (77% of account), no hard stops, held overnight |

## Notes & Reminders

- **PDT Rule:** With $25K+ you can day trade freely. Drop below $25K and you're limited to 3 day trades per 5 rolling business days.
- **Tax Implications:** Day trading profits are taxed as short-term capital gains (ordinary income rate). Keep records.
- **Wash Sale Rule:** Can't claim a loss if you rebuy the same or substantially identical security within 30 days.
- **Trayd MCP Token:** Expires between sessions — run `/mcp` → select trayd → Authorize if you get auth errors.
- This is a living document — updated with real trading lessons as strategy evolves.

---

*Disclaimer: This is for educational and personal research purposes. Past performance does not guarantee future results. Day trading involves substantial risk of loss. Never trade with money you can't afford to lose.*
