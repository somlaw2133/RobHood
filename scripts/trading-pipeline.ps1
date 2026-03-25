<#
.SYNOPSIS
    Robinhood Day Trading Pipeline — Automated Pre-Market & Mid-Day Analysis
.DESCRIPTION
    Runs twice daily via Windows Task Scheduler:
      - 8:00 AM ET  → Pre-market scan, gap analysis, watchlist generation
      - 12:00 PM ET → Mid-day P&L review, position check, afternoon setups

    Uses Claude CLI with Robinhood MCP servers to analyze market data,
    scan for setups, and generate trading briefings.

.NOTES
    Author:  Tobi
    Version: 1.0.0
    Date:    2026-03-17
    Requires: Claude CLI, Robinhood MCP servers configured
#>

# ============================================================================
# CONFIGURATION
# ============================================================================

# Allow running individual functions via parameter
param(
    [ValidateSet("auto", "premarket", "midday", "journal", "weekly", "full")]
    [string]$Mode = "auto"
)

$ErrorActionPreference = "Stop"

# Paths
$ProjectRoot     = $PSScriptRoot | Split-Path -Parent
$LogDir          = Join-Path $ProjectRoot "logs"
$WatchlistDir    = Join-Path $ProjectRoot "watchlists"
$ReportsDir      = Join-Path $ProjectRoot "reports"
$ClaudeMdPath    = Join-Path $ProjectRoot "CLAUDE.md"

# Trading Parameters
$AccountSize     = 25000
$DailyTarget     = 1000
$MaxDailyLoss    = 500
$MaxRiskPerTrade = 0.02  # 2% per trade
$MaxPositions    = 4

# Timing
$TimeZone        = "Eastern Standard Time"
$PreMarketHour   = 8
$MidDayHour      = 12

# Claude CLI config
$ClaudeCLI       = "claude"  # Assumes claude is in PATH

# ============================================================================
# HELPER FUNCTIONS
# ============================================================================

function Get-EasternTime {
    <# Returns current time in Eastern Time #>
    $tz = [TimeZoneInfo]::FindSystemTimeZoneById($TimeZone)
    return [TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, $tz)
}

function Get-SessionType {
    <# Determines if this is a pre-market or mid-day run #>
    $etNow = Get-EasternTime
    $hour = $etNow.Hour

    if ($hour -lt 10) {
        return "pre-market"
    } elseif ($hour -ge 11 -and $hour -lt 14) {
        return "mid-day"
    } else {
        return "ad-hoc"
    }
}

function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO"
    )
    $timestamp = (Get-EasternTime).ToString("yyyy-MM-dd HH:mm:ss")
    $logEntry = "[$timestamp ET] [$Level] $Message"
    Write-Host $logEntry

    # Also append to daily log file
    $dailyLog = Join-Path $LogDir "$((Get-EasternTime).ToString('yyyy-MM-dd')).log"
    Add-Content -Path $dailyLog -Value $logEntry
}

function Ensure-Directories {
    <# Create directories if they don't exist #>
    @($LogDir, $WatchlistDir, $ReportsDir) | ForEach-Object {
        if (-not (Test-Path $_)) {
            New-Item -ItemType Directory -Path $_ -Force | Out-Null
            Write-Log "Created directory: $_"
        }
    }
}

function Test-ClaudeCLI {
    <# Verify Claude CLI is available #>
    try {
        $version = & $ClaudeCLI --version 2>&1
        Write-Log "Claude CLI found: $version"
        return $true
    }
    catch {
        Write-Log "Claude CLI not found in PATH. Install from https://claude.ai/claude-code" "ERROR"
        return $false
    }
}

function Invoke-Claude {
    <#
    .SYNOPSIS
        Sends a prompt to Claude CLI and captures the response
    .PARAMETER Prompt
        The prompt to send to Claude
    .PARAMETER OutputFile
        Optional file to save the response to
    #>
    param(
        [Parameter(Mandatory)]
        [string]$Prompt,
        [string]$OutputFile = $null
    )

    Write-Log "Sending prompt to Claude..."

    try {
        # Use --print flag for non-interactive output
        $response = $Prompt | & $ClaudeCLI --print 2>&1

        if ($OutputFile) {
            $response | Out-File -FilePath $OutputFile -Encoding utf8
            Write-Log "Response saved to: $OutputFile"
        }

        return $response
    }
    catch {
        Write-Log "Claude CLI error: $_" "ERROR"
        return $null
    }
}

function Get-WatchlistJson {
    <# Extract a watchlist JSON object from a model response #>
    param(
        [string]$Text
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return $null
    }

    $patterns = @(
        '(?s)\[WATCHLIST_JSON_START\]\s*(\{.*?\})\s*\[WATCHLIST_JSON_END\]',
        '(?s)```json\s*([\s\S]*?)```',
        '(?s)(\{[\s\S]*?"watchlist"[\s\S]*?\})'
    )

    foreach ($pattern in $patterns) {
        if ($Text -match $pattern) {
            $candidate = $Matches[1].Trim()
            try {
                $null = $candidate | ConvertFrom-Json -ErrorAction Stop
                return $candidate
            }
            catch {
                continue
            }
        }
    }

    return $null
}

# ============================================================================
# CORE PIPELINE FUNCTIONS
# ============================================================================

function Run-PreMarketScan {
    <# Pre-market analysis: gaps, news, watchlist generation #>

    Write-Log "========== PRE-MARKET SCAN STARTING =========="
    $date = (Get-EasternTime).ToString("yyyy-MM-dd")
    $briefingFile = Join-Path $LogDir "$date-premarket.md"
    $watchlistFile = Join-Path $WatchlistDir "current.json"

    # --- Step 1: Market Overview + Gap Scan ---
    Write-Log "Step 1: Scanning pre-market gaps and movers..."

    $scanPrompt = @"
You are a day trading analyst. Today is $date. Perform a comprehensive pre-market scan:

## Tasks:
1. **Gap Scan**: Identify the top 10 stocks gapping UP and top 10 gapping DOWN more than 3% in pre-market.
   For each, include: ticker, gap %, pre-market volume, catalyst (earnings/news/technical).

2. **Sector Heat Map**: Which sectors are leading/lagging pre-market? Note any rotation.

3. **Key Levels**: For the top 5 most tradeable setups, identify:
   - Entry zone
   - Stop loss level
   - Target 1 (2:1 R/R) and Target 2 (3:1 R/R)
   - Why this setup works (volume, catalyst, pattern)

4. **Risk Events**: Any macro events today? (Fed speakers, economic data, earnings before open)

5. **Market Sentiment**: Check VIX level, S&P 500 futures, QQQ futures direction.

## Rules:
- Focus on stocks with >500K pre-market volume
- Prefer stocks $5-$200 price range
- Flag any stocks with earnings today (risky for day trades)
- Use technical indicators: VWAP, EMA 9/20, RSI, relative volume

## Output Format:
Generate a clean markdown briefing. End with a JSON watchlist block of top 5-8 actionable tickers wrapped in:
[WATCHLIST_JSON_START]
{
  "date": "$date",
  "session": "pre-market",
  "watchlist": [
    {"ticker": "AAPL", "bias": "long", "entry": 185.50, "stop": 184.00, "target1": 188.50, "target2": 190.00, "catalyst": "reason"}
  ]
}
[WATCHLIST_JSON_END]

Use your Robinhood MCP tools to pull real portfolio data and current positions if available.
"@

    $scanResult = Invoke-Claude -Prompt $scanPrompt -OutputFile $briefingFile

    # --- Step 2: Extract watchlist JSON ---
    Write-Log "Step 2: Extracting watchlist..."

    $jsonBlock = Get-WatchlistJson -Text $scanResult
    if ($jsonBlock) {
        $jsonBlock | Out-File -FilePath $watchlistFile -Encoding utf8
        Write-Log "Watchlist saved to: $watchlistFile"
    } else {
        Write-Log "Could not extract JSON watchlist from scan results" "WARN"
    }

    # --- Step 3: Portfolio Check ---
    Write-Log "Step 3: Checking current portfolio positions..."

    $portfolioPrompt = @"
Check my current Robinhood portfolio using the MCP tools. Report:
1. Current positions and their P&L
2. Buying power available
3. Any open orders
4. Account value vs. $AccountSize starting balance

Keep it concise — this is appended to the pre-market briefing.
"@

    $portfolioResult = Invoke-Claude -Prompt $portfolioPrompt

    # Append portfolio data to briefing
    if ($portfolioResult) {
        "`n---`n## Portfolio Status`n$portfolioResult" | Add-Content -Path $briefingFile
    }

    Write-Log "========== PRE-MARKET SCAN COMPLETE =========="
    Write-Log "Briefing saved: $briefingFile"
}

function Run-MidDayReview {
    <# Mid-day review: P&L, position management, afternoon setups #>

    Write-Log "========== MID-DAY REVIEW STARTING =========="
    $date = (Get-EasternTime).ToString("yyyy-MM-dd")
    $reviewFile = Join-Path $LogDir "$date-midday.md"
    $watchlistFile = Join-Path $WatchlistDir "current.json"

    # Load current watchlist for context
    $watchlistContext = ""
    if (Test-Path $watchlistFile) {
        $watchlistContext = Get-Content $watchlistFile -Raw
    }

    # --- Step 1: P&L and Position Review ---
    Write-Log "Step 1: Reviewing P&L and open positions..."

    $reviewPrompt = @"
You are a day trading analyst performing a mid-day review. Today is $date, approximately 12:00 PM ET.

## Current Watchlist Context:
$watchlistContext

## Tasks:

1. **P&L Report**: Use Robinhood MCP to pull:
   - Today's realized P&L (closed trades)
   - Unrealized P&L (open positions)
   - Total day P&L vs. target of $${DailyTarget}
   - Account balance vs. starting $${AccountSize}

2. **Open Position Management**: For each open position:
   - Current price vs. entry
   - Is the stop-loss still appropriate? Suggest trailing stop adjustments.
   - Should we take partial profits?
   - Risk remaining on the position

3. **Afternoon Setups (Power Hour 2:00-3:30 PM)**:
   - Identify 3-5 fresh setups for the afternoon session
   - Look for: breakout consolidations, VWAP reclaims, volume shelf patterns
   - Include entry, stop, target levels

4. **Risk Check**:
   - Are we within the -$${MaxDailyLoss} max daily loss limit?
   - How many day trades used this week? (PDT tracking)
   - Buying power remaining

5. **Market Conditions Update**:
   - Market direction since open (trending or choppy?)
   - VIX movement
   - Any breaking news affecting our positions?

## Decision Framework:
- If daily P&L > +$${DailyTarget}: Consider locking in profits, reduce size
- If daily P&L between $0 and +$${DailyTarget}: Normal operations, look for setups
- If daily P&L between $0 and -$${MaxDailyLoss}: Reduce position size by 50%
- If daily P&L < -$${MaxDailyLoss}: STOP TRADING. Close all positions.

Output as a clean markdown report.
"@

    $reviewResult = Invoke-Claude -Prompt $reviewPrompt -OutputFile $reviewFile

    # --- Step 2: Update watchlist with afternoon plays ---
    Write-Log "Step 2: Updating watchlist with afternoon setups..."

    $updatePrompt = @"
Based on the mid-day review, generate an UPDATED watchlist JSON for the afternoon session.
Include any morning positions still open plus new afternoon setups.
Format:
[WATCHLIST_JSON_START]
{
  "date": "$date",
  "session": "afternoon",
  "watchlist": [
    {"ticker": "AAPL", "bias": "long", "entry": 185.50, "stop": 184.00, "target1": 188.50, "target2": 190.00, "catalyst": "reason", "status": "watching|active|closed"}
  ]
}
[WATCHLIST_JSON_END]
"@

    $updateResult = Invoke-Claude -Prompt $updatePrompt

    $jsonBlock = Get-WatchlistJson -Text $updateResult
    if ($jsonBlock) {
        $jsonBlock | Out-File -FilePath $watchlistFile -Encoding utf8
        Write-Log "Afternoon watchlist updated"
    } else {
        Write-Log "Could not extract afternoon watchlist JSON from review results" "WARN"
    }

    Write-Log "========== MID-DAY REVIEW COMPLETE =========="
    Write-Log "Review saved: $reviewFile"
}

function Run-TradeJournal {
    <# End-of-day trade journal entry (can be run manually or added as 3rd schedule) #>

    Write-Log "========== TRADE JOURNAL =========="
    $date = (Get-EasternTime).ToString("yyyy-MM-dd")
    $journalFile = Join-Path $LogDir "$date.md"

    $journalPrompt = @"
Generate a complete end-of-day trade journal for $date.

Use Robinhood MCP to pull ALL trades executed today. For each trade:
- Ticker, direction (long/short)
- Entry price, exit price
- Position size (shares)
- P&L (dollar and percentage)
- Time held
- Setup type (gap play, breakout, VWAP bounce, etc.)
- What went right / what went wrong
- Screenshot note (manual — remind Tobi to attach chart screenshots)

## Summary Section:
- Total trades today
- Win rate (winners / total)
- Total P&L
- Best trade and worst trade
- Lessons learned
- Grade the day (A through F)
- Mood / discipline notes

Format as a clean markdown daily journal.
"@

    Invoke-Claude -Prompt $journalPrompt -OutputFile $journalFile
    Write-Log "Journal saved: $journalFile"
}

# ============================================================================
# WEEKLY REPORT (Run manually or on Fridays)
# ============================================================================

function Run-WeeklyReport {
    $date = (Get-EasternTime).ToString("yyyy-MM-dd")
    $weekFile = Join-Path $ReportsDir "week-of-$date.md"

    # Gather all daily logs from this week
    $weekStart = (Get-EasternTime).AddDays(-((Get-EasternTime).DayOfWeek.value__ - 1))
    $dailyLogs = Get-ChildItem $LogDir -Filter "*.md" |
        Where-Object { $_.LastWriteTime -ge $weekStart }

    $logContext = $dailyLogs | ForEach-Object {
        "### $($_.BaseName)`n$(Get-Content $_.FullName -Raw)`n"
    } | Out-String

    $weeklyPrompt = @"
Generate a weekly trading performance report based on these daily journals:

$logContext

Include:
1. Weekly P&L summary (daily breakdown)
2. Win rate and average R/R
3. Best and worst days
4. Most profitable setup type
5. Biggest mistakes / areas to improve
6. Plan adjustments for next week
7. Account growth chart data (for plotting)

Format as a professional weekly report in markdown.
"@

    Invoke-Claude -Prompt $weeklyPrompt -OutputFile $weekFile
    Write-Log "Weekly report saved: $weekFile"
}

# ============================================================================
# MAIN EXECUTION
# ============================================================================

function Main {
    Write-Host ""
    Write-Host "==============================================" -ForegroundColor Cyan
    Write-Host "  ROBINHOOD DAY TRADING PIPELINE v1.0" -ForegroundColor Cyan
    Write-Host "  Powered by Claude + MCP Servers" -ForegroundColor Cyan
    Write-Host "==============================================" -ForegroundColor Cyan
    Write-Host ""

    # Setup
    Ensure-Directories

    # Verify Claude CLI
    if (-not (Test-ClaudeCLI)) {
        Write-Log "Aborting: Claude CLI not available" "ERROR"
        exit 1
    }

    # Determine session type
    $session = Get-SessionType
    Write-Log "Session type detected: $session"
    Write-Log "Eastern Time: $((Get-EasternTime).ToString('yyyy-MM-dd HH:mm:ss'))"

    # Run appropriate pipeline
    switch ($session) {
        "pre-market" {
            Run-PreMarketScan
        }
        "mid-day" {
            Run-MidDayReview
        }
        "ad-hoc" {
            Write-Log "Running in ad-hoc mode. Select a function:"
            Write-Host "  1. Pre-Market Scan"
            Write-Host "  2. Mid-Day Review"
            Write-Host "  3. Trade Journal (EOD)"
            Write-Host "  4. Weekly Report"
            Write-Host "  5. Full Pipeline (all steps)"

            $choice = Read-Host "Enter choice (1-5)"
            switch ($choice) {
                "1" { Run-PreMarketScan }
                "2" { Run-MidDayReview }
                "3" { Run-TradeJournal }
                "4" { Run-WeeklyReport }
                "5" {
                    Run-PreMarketScan
                    Run-MidDayReview
                    Run-TradeJournal
                }
                default { Write-Log "Invalid choice" "ERROR" }
            }
        }
    }

    Write-Host ""
    Write-Log "Pipeline complete. Happy trading, Tobi!"
    Write-Host ""
}

# ============================================================================
# ENTRY POINT
# ============================================================================

switch ($Mode) {
    "auto"      { Main }
    "premarket" { Ensure-Directories; Run-PreMarketScan }
    "midday"    { Ensure-Directories; Run-MidDayReview }
    "journal"   { Ensure-Directories; Run-TradeJournal }
    "weekly"    { Ensure-Directories; Run-WeeklyReport }
    "full"      { Ensure-Directories; Run-PreMarketScan; Run-MidDayReview; Run-TradeJournal }
}
