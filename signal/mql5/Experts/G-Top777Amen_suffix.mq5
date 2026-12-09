//+------------------------------------------------------------------+
//|                                                   FXJEFE_EA.mq5  |
//|                                       Copyright 2023, NikoFXjefe |
//|                                       https://nikofxjefe.no      |
//+------------------------------------------------------------------+
#property copyright "NikoFXjefe"
#property link      "https://nikofxjefe.no"
#property version   "7.77"
#property strict
#property description "FXJEFE XGBOOST SERVER LIVE – BEST MODEL"

#include <Trade\Trade.mqh>
#include <Trade\SymbolInfo.mqh>
#include <Trade\PositionInfo.mqh>
#include <Files\FileTxt.mqh>
#include <Math\Stat\Math.mqh>

// Enums for Configuration
enum ENUM_AccountSize { Acct_100, Acct_5K, Acct_10K, Acct_25K, Acct_50K, Acct_100K, Acct_200K };
enum ENUM_PHASE_TYPE { Phase_1, Phase_2, Phase_3 };
enum ENUM_TIMEFRAME { TF_M5 = PERIOD_M5, TF_M15 = PERIOD_M15, TF_H1 = PERIOD_H1 };
enum ENUM_SIGNAL_MODE { AI_Only, Strategies_Only, Both };

// Input Parameters
input ENUM_AccountSize AccountSize = Acct_100;    // Account Size
input ENUM_PHASE_TYPE PhaseType = Phase_1;       // Trading Phase
input ENUM_SIGNAL_MODE SignalMode = AI_Only;     // Signal Mode (AI Only for pure AI execution)
input double RiskPercent = 0.3;                  // Risk per trade (%)
input double TotalProfitTargetPct = 777.7;        // Profit target (%)
input int MinTradingDays = 1;                    // Minimum trading days
input bool InputAllowTrading = true;             // Allow trading
input string AI_API_URL = "http://127.0.0.1:8080/predict"; // AI API URL
input string API_Key = "";                       // API Key
input string SecurityKey = "REDACTED_SET_LOCALLY"; // Security Key
input string LTDM_API_URL = "http://127.0.0.1:8080/ltdm/predict"; // LTDM API URL
input string FetchSentiment_API_URL = "http://127.0.0.1:8081/sentiment"; // Sentiment API URL
input string LTDM_API_Key = "";                  // LTDM API Key
input int MaxOpenTrades = 3;                     // Max open trades
input int MaxDailyTrades = 1000;                 // Max daily trades
input double MaxPairExposure_Pct = 25.0;         // Max pair exposure (%)
input double MaxLeverage = 100.0;                 // Max leverage
input double MaxVaR_Pct = 2.3;                   // Max Value at Risk (%)
input double CircuitBreakerDrop_Pct = 3.0;       // Daily loss limit (%)
input int ATR_Period = 10;                       // ATR period
input double MaxSlippagePips = 50.0;             // Max slippage (pips)
input double PartialExitPips = 20.0;             // Partial exit (pips)
input double TP2Pips = 40.0;                     // TP2 (pips)
input double TPBEPips = 10.0;                    // TP Break-Even (pips)
input double ConfidenceThreshold = 0.60;         // Min AI confidence
input string CSV_FOLDER = "auto"; // Subfolder of MT5 Common\Files; "auto" = this account's broker (Eightcap, FTMO, ...), as GenerateFeatures333_eightcap writes it
input bool UseCSVIndicators = true;             // Use indicators from CSV
input bool EnableMultiTimeframe = true;          // Enable multi-timeframe analysis
input bool EnableLogging = true;                 // Enable detailed logging
input double VolatilityThreshold = 1.5;          // Volatility multiplier for risk adjustment
input bool UseMicroBreakout = true;              // Use MicroBreakout strategy as filter
input bool UsePullbackTrend = true;              // Use PullbackTrend strategy as filter
input double MaxCorrelation = 0.3;               // Max correlation for pairs
input int FirstSessionStart = 0;                 // First session start hour (0-23)
input int FirstSessionEnd = 24;                  // First session end hour (0-23)
input bool NoSundayTrading = false;              // Disable trading on Sunday

// Global Variables
string dynamicPairList[]; // Dynamic array
int totalPairs = 12; // Matches array size (12 symbols)
double cachedATR[][3], cachedPrice[], cachedIndicators[][27];
double g_maxBalance, g_dailyStartEquity, g_initialBalance;
datetime g_lastDayReset = 0;
int g_dailyTradesCount = 0;
bool g_profitTargetReached = false;
bool dailyLossExceeded = false;
double g_totalProfitTarget = TotalProfitTargetPct / 9999999.0;
double g_profitBuffer = 0.005; // 0.5% buffer
CTrade trade;
CSymbolInfo symbolInfo;
CPositionInfo positionInfo;
int tradesPerPair[];
string last_good_signal[];
datetime last_api_call[];
double tokyoHigh[], tokyoLow[];
double garchVolatility[];
double lastPrice[];
double garchAlpha = 0.1, garchBeta = 0.85, garchOmega = 0.00001;
bool tradingEnabled = true;

// Indicator Handles for Multi-Timeframe Analysis
int atrHandles[][3], emaFastHandles[][3], emaSlowHandles[][3], rsiHandles[][3], macdHandles[][3];
int bandsHandles[][3], rocHandles[][3], stochasticHandles[][3], cciHandles[][3], wprHandles[][3];
int momentumHandles[][3], adxHandles[][3], rviHandles[][3], obvHandles[][3], adHandles[][3];
int supertrendHandles[][3], hmaHandles[][3], ichimokuHandles[][3], sarHandles[][3], dpoHandles[][3];
int vwapHandles[][3], volOscHandles[][3], chaikinHandles[][3];

// Struct for candidate trades
struct FXJEFE_CandidateTrade {
   string pair;
   string strategyName;
   ENUM_ORDER_TYPE orderType;
   double lotSize;
   double openPrice;
   double stopLoss;
   double takeProfit;
   double momentumScore;
};

// --- Utility Functions ---

// Base name without any broker suffix:
// EURUSD.i / EURUSD.r / EURUSD-ECN / EURUSD_raw / EURUSD# / EURUSDm -> EURUSD, US30.cash -> US30
string NormalizeSymbol(string symbol) {
   string s = symbol;
   StringTrimLeft(s);
   StringTrimRight(s);
   int n = StringLen(s);
   for (int i = 1; i < n; i++) {
      ushort c = StringGetCharacter(s, i);
      if (c == '.' || c == '-' || c == '_' || c == '#' || c == '!' || c == '+') {
         s = StringSubstr(s, 0, i);
         break;
      }
   }
   n = StringLen(s);
   int end = n;
   while (end > 0) {
      ushort c = StringGetCharacter(s, end - 1);
      if (c >= 'a' && c <= 'z') end--;
      else break;
   }
   if (end < n && end >= 3) {
      string root = StringSubstr(s, 0, end);
      string upper = root;
      StringToUpper(upper);
      if (upper == root) s = root;
   }
   StringToUpper(s);
   return s;
}

// This server's name for a symbol given in any suffix form ("" if the server has none):
// the exact name, then the plain base, then base + ".i" (Eightcap), then the shortest other suffix.
string ResolveBrokerSymbol(string wanted) {
   bool isCustom = false;
   if (SymbolExist(wanted, isCustom)) return wanted;
   string base = NormalizeSymbol(wanted);
   if (SymbolExist(base, isCustom)) return base;
   if (SymbolExist(base + ".i", isCustom)) return base + ".i";
   string best = "";
   int total = SymbolsTotal(false);
   for (int i = 0; i < total; i++) {
      string name = SymbolName(i, false);
      if (NormalizeSymbol(name) != base) continue;
      if (best == "" || StringLen(name) < StringLen(best) || (StringLen(name) == StringLen(best) && name < best))
         best = name;
   }
   return best;
}

void RemoveDuplicateSymbols() {
   string uniquePairs[];
   ArrayResize(uniquePairs, 0);
   for (int i = 0; i < ArraySize(dynamicPairList); i++) {
      string normalized = ResolveBrokerSymbol(dynamicPairList[i]);
      if (normalized == "") {
         Print("Symbol not on this server in any suffix form: ", dynamicPairList[i]);
         continue;
      }
      if (normalized != dynamicPairList[i])
         Print("Symbol ", dynamicPairList[i], " -> ", normalized);
      SymbolSelect(normalized, true); // add to Market Watch so prices and indicators load
      bool isDuplicate = false;
      for (int j = 0; j < ArraySize(uniquePairs); j++) {
         if (uniquePairs[j] == normalized) {
            isDuplicate = true;
            break;
         }
      }
      if (!isDuplicate) {
         ArrayResize(uniquePairs, ArraySize(uniquePairs) + 1);
         uniquePairs[ArraySize(uniquePairs) - 1] = normalized;
      }
   }
   ArrayResize(dynamicPairList, ArraySize(uniquePairs));
   ArrayCopy(dynamicPairList, uniquePairs);
   totalPairs = ArraySize(dynamicPairList);
   Log("Removed duplicates. Total unique pairs: " + IntegerToString(totalPairs));
}

void ValidateDynamicPairList() {
   for (int i = ArraySize(dynamicPairList) - 1; i >= 0; i--) {
      // Existence + Market Watch, not bid: a just-selected symbol can show bid 0 until its first tick.
      bool isCustom = false;
      if (!SymbolExist(dynamicPairList[i], isCustom) || !SymbolSelect(dynamicPairList[i], true)) {
         Print("Removing invalid symbol: ", dynamicPairList[i]);
         ArrayRemove(dynamicPairList, i);
      }
   }
   totalPairs = ArraySize(dynamicPairList);
   if (totalPairs == 0) {
      Print("No valid symbols in dynamicPairList. EA will not trade.");
      tradingEnabled = false;
   }
}

void ArrayRemove(string &arr[], int index) {
   int size = ArraySize(arr);
   if (index < 0 || index >= size) return;
   string temp[];
   ArrayResize(temp, size - 1);
   for (int i = 0; i < index; i++) temp[i] = arr[i];
   for (int i = index + 1; i < size; i++) temp[i - 1] = arr[i];
   ArrayCopy(arr, temp);
}

void ArrayAppend(FXJEFE_CandidateTrade &arr[], FXJEFE_CandidateTrade &item) {
   int size = ArraySize(arr);
   ArrayResize(arr, size + 1);
   arr[size] = item;
}

bool IsTradingAllowedNow() {
   MqlDateTime timeStruct;
   TimeToStruct(TimeGMT(), timeStruct);
   int hour = timeStruct.hour;
   if (NoSundayTrading && timeStruct.day_of_week == 0) return false;
   return (hour >= FirstSessionStart && hour < FirstSessionEnd);
}

void UpdateGARCHVolatility() {
   for (int i = 0; i < totalPairs; i++) {
      if (!symbolInfo.Name(dynamicPairList[i])) continue;
      double price = SymbolInfoDouble(dynamicPairList[i], SYMBOL_BID);
      if (lastPrice[i] > 0 && price > 0) {
         double ret = MathLog(price / lastPrice[i]);
         garchVolatility[i] = MathSqrt(garchOmega + garchAlpha * MathPow(ret, 2) + garchBeta * MathPow(garchVolatility[i], 2));
      }
      lastPrice[i] = price;
   }
}

// --- Logging Functions ---

void Log(string message) {
   if (EnableLogging) {
      Print("[FXJEFE] ", TimeToString(TimeCurrent(), TIME_DATE|TIME_MINUTES|TIME_SECONDS), " - ", message);
   }
}

// Folder named after this account's broker: first word of the account company
// ("Eightcap Global Limited" -> "Eightcap", "FTMO Global Markets Ltd" -> "FTMO").
// Common\Files is shared by every terminal on this PC, so each broker gets its own folder
// and never reads another broker's prices. "Unknown" (a folder nobody writes) until the account is known.
string BrokerFolder() {
   string src = AccountInfoString(ACCOUNT_COMPANY);
   string out = "";
   for (int i = 0; i < StringLen(src); i++) {
      ushort c = StringGetCharacter(src, i);
      bool alnum = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9');
      if (!alnum) {
         if (out != "") break;
         continue;
      }
      out += ShortToString(c);
   }
   return out == "" ? "Unknown" : out;
}

// MT5 opens files only inside its sandbox; with FILE_COMMON that is
// %APPDATA%\MetaQuotes\Terminal\Common\Files. CSV_FOLDER is a subfolder of it;
// "auto" (or empty, or an absolute path, which MT5 cannot open) means BrokerFolder().
string CsvPath(string fileName) {
   string dir = CSV_FOLDER;
   StringTrimLeft(dir);
   StringTrimRight(dir);
   StringReplace(dir, "/", "\\");
   if (dir == "" || dir == "auto" || StringFind(dir, ":") >= 0 || StringSubstr(dir, 0, 2) == "\\\\") {
      dir = BrokerFolder();
   }
   while (StringLen(dir) > 0 && StringGetCharacter(dir, 0) == '\\') dir = StringSubstr(dir, 1);
   while (StringLen(dir) > 0 && StringGetCharacter(dir, StringLen(dir) - 1) == '\\') dir = StringSubstr(dir, 0, StringLen(dir) - 1);
   if (dir == "") return fileName;
   return dir + "\\" + fileName;
}

void LogFeatures(string pair, string time, double price, double &indicators[]) {
   if (!EnableLogging) return;
   CFileTxt file;
   // Own log file: FXJEFE_Features.csv is the INPUT from GenerateFeatures333 and must not be overwritten.
   string path = CsvPath("FXJEFE_Features_log.csv");
   int handle = file.Open(path, FILE_WRITE | FILE_TXT | FILE_COMMON);
   if (handle == INVALID_HANDLE) {
      if (file.Open(path, FILE_READ | FILE_WRITE | FILE_TXT | FILE_COMMON) == INVALID_HANDLE) {
         Log("Failed to open " + path + ": " + IntegerToString(GetLastError()));
         return;
      }
      file.Seek(0, SEEK_END);
   } else {
      file.WriteString("time,symbol,price,atr,ema_diff,rsi,macd_diff,vwap,price_vwap_diff,bb_position,roc,stochastic,cci,williams,momentum,realized_vol,chaikin_vol,adx,rvi,obv,volume_delta,ad_line,vol_osc,supertrend,hma,ichimoku_tenkan,sar,dpo,spread,sentiment\n");
   }
   string line = time + "," + pair + "," + DoubleToString(price, 6);
   for (int i = 0; i < 27; i++) {
      line += "," + DoubleToString(indicators[i], 6);
   }
   file.WriteString(line + "\n");
   file.Close();
   Log("Logged features for " + pair + " at " + time);
}

void LogTradeOpen(ulong ticket, string pair, string direction, double lotSize, double openPrice, double sl, double tp) {
   if (!EnableLogging) return;
   CFileTxt file;
   string path = CsvPath("FXJEFE_trades.csv");
   int handle = file.Open(path, FILE_WRITE | FILE_TXT | FILE_COMMON);
   if (handle == INVALID_HANDLE) {
      if (file.Open(path, FILE_READ | FILE_WRITE | FILE_TXT | FILE_COMMON) == INVALID_HANDLE) {
         Log("Failed to open " + path + ": " + IntegerToString(GetLastError()));
         return;
      }
      file.Seek(0, SEEK_END);
   } else {
      file.WriteString("ticket,time,symbol,direction,lot_size,open_price,sl,tp\n");
   }
   string line = IntegerToString(ticket) + "," + TimeToString(TimeCurrent(), TIME_DATE|TIME_MINUTES|TIME_SECONDS) + "," +
                 pair + "," + direction + "," + DoubleToString(lotSize, 2) + "," + DoubleToString(openPrice, 6) + "," +
                 DoubleToString(sl, 6) + "," + DoubleToString(tp, 6);
   file.WriteString(line + "\n");
   file.Close();
   Log("Logged trade open: Ticket " + IntegerToString(ticket) + ", " + pair + ", " + direction);
}

void LogTradeOutcome(ulong ticket, double profit, double closePrice) {
   if (!EnableLogging) return;
   CFileTxt file;
   string path = CsvPath("FXJEFE_trades_outcomes.csv");
   int handle = file.Open(path, FILE_WRITE | FILE_TXT | FILE_COMMON);
   if (handle == INVALID_HANDLE) {
      if (file.Open(path, FILE_READ | FILE_WRITE | FILE_TXT | FILE_COMMON) == INVALID_HANDLE) {
         Log("Failed to open " + path + ": " + IntegerToString(GetLastError()));
         return;
      }
      file.Seek(0, SEEK_END);
   } else {
      file.WriteString("ticket,close_time,profit,close_price\n");
   }
   string line = IntegerToString(ticket) + "," + TimeToString(TimeCurrent(), TIME_DATE|TIME_MINUTES|TIME_SECONDS) + "," +
                 DoubleToString(profit, 2) + "," + DoubleToString(closePrice, 6);
   file.WriteString(line + "\n");
   file.Close();
   Log("Logged trade outcome: Ticket " + IntegerToString(ticket) + ", Profit: " + DoubleToString(profit, 2));
}

// --- Security and Validation ---

bool CheckSecurityKey() {
   if (SecurityKey != "REDACTED_SET_LOCALLY") {
      Log("Security Key mismatch. EA disabled.");
      return false;
   }
   Log("Security Key verified.");
   return true;
}

int ArraySearchString(string &arr[], string value) {
   for (int i = 0; i < ArraySize(arr); i++) {
      if (NormalizeSymbol(arr[i]) == NormalizeSymbol(value)) {
         return i;
      }
   }
   return -1;
}

// --- Profit and Trade Management ---

double CalculateTotalProfit() {
   double totalProfit = 0.0;
   for (int i = 0; i < PositionsTotal(); i++) {
      ulong ticket = PositionGetTicket(i);
      if (PositionSelectByTicket(ticket)) {
         double profit = 0.0, commission = 0.0, swap = 0.0;
         PositionGetDouble(POSITION_PROFIT, profit);
         PositionGetDouble(POSITION_SWAP, swap);
         totalProfit += profit + commission + swap;
      }
   }
   double profitPct = (totalProfit / g_initialBalance) * 100.0;
   Log("Total Profit: " + DoubleToString(profitPct, 2) + "%");
   return profitPct;
}

bool CheckProfitTarget() {
   double currentEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   double targetEquity = g_initialBalance * (1 + g_totalProfitTarget + g_profitBuffer);
   if (currentEquity >= targetEquity) {
      Log("Profit target of " + DoubleToString(TotalProfitTargetPct, 1) + "% reached. Equity: " + DoubleToString(currentEquity, 2));
      return true;
   }
   return false;
}

void CloseAllTrades() {
   for (int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if (PositionSelectByTicket(ticket)) {
         double closePrice = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? SymbolInfoDouble(PositionGetString(POSITION_SYMBOL), SYMBOL_BID) : SymbolInfoDouble(PositionGetString(POSITION_SYMBOL), SYMBOL_ASK);
         double profit = PositionGetDouble(POSITION_PROFIT);
         if (trade.PositionClose(ticket)) {
            Log("Closed trade ticket: " + IntegerToString(ticket));
            LogTradeOutcome(ticket, profit, closePrice);
         } else {
            Log("Failed to close trade ticket: " + IntegerToString(ticket) + ". Error: " + IntegerToString(GetLastError()));
         }
      }
   }
}

// --- Risk and Trade Execution ---

double CalculateLotSize(string pair, double slPrice, double openPrice, ENUM_ORDER_TYPE orderType, double atr) {
   if (!symbolInfo.Name(pair)) {
      Log("Invalid symbol in CalculateLotSize: " + pair);
      return SymbolInfoDouble(pair, SYMBOL_VOLUME_MIN);
   }
   double riskMultiplier = 1.0;
   switch(AccountSize) {
      case Acct_5K:   riskMultiplier = 0.5; break;
      case Acct_10K:  riskMultiplier = 1.0; break;
      case Acct_25K:  riskMultiplier = 2.0; break;
      case Acct_50K:  riskMultiplier = 3.0; break;
      case Acct_100K: riskMultiplier = 4.0; break;
      case Acct_200K: riskMultiplier = 5.0; break;
   }
   double riskAmount = AccountInfoDouble(ACCOUNT_BALANCE) * (RiskPercent / 100.0) * riskMultiplier;
   double volatilityAdjustment = MathMin(1.0, atr * VolatilityThreshold);
   riskAmount *= volatilityAdjustment;
   double pipValue = SymbolInfoDouble(pair, SYMBOL_TRADE_TICK_VALUE);
   double slDistance = MathAbs(openPrice - slPrice) / SymbolInfoDouble(pair, SYMBOL_POINT);
   if (slDistance == 0) {
      Log("Zero SL distance for " + pair);
      return SymbolInfoDouble(pair, SYMBOL_VOLUME_MIN);
   }
   double lotSize = riskAmount / (slDistance * pipValue);
   double minLot = SymbolInfoDouble(pair, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(pair, SYMBOL_VOLUME_MAX);
   double stepLot = SymbolInfoDouble(pair, SYMBOL_VOLUME_STEP);
   double maxRiskLot = AccountInfoDouble(ACCOUNT_BALANCE) * 0.01 / (slDistance * pipValue);
   lotSize = MathMin(lotSize, maxRiskLot);
   int steps = (int)MathFloor((lotSize - minLot) / stepLot);
   lotSize = minLot + steps * stepLot;
   lotSize = MathMax(minLot, MathMin(maxLot, lotSize));
   Log("Calculated LotSize for " + pair + ": " + DoubleToString(lotSize, 2) + ", RiskMultiplier: " + DoubleToString(riskMultiplier, 2));
   return lotSize;
}

bool CheckLiquidity(string pair) {
   if (!symbolInfo.Name(pair)) {
      Log("Invalid symbol for liquidity check: " + pair);
      return false;
   }
   double bid = SymbolInfoDouble(pair, SYMBOL_BID);
   double ask = SymbolInfoDouble(pair, SYMBOL_ASK);
   double spread = (ask - bid) / SymbolInfoDouble(pair, SYMBOL_POINT);
   if (bid <= 0 || ask <= 0 || spread > MaxSlippagePips) {
      Log("Liquidity check failed for " + pair + ". Bid: " + DoubleToString(bid, 6) + ", Ask: " + DoubleToString(ask, 6) + ", Spread: " + DoubleToString(spread, 1));
      return false;
   }
   Log("Liquidity check passed for " + pair + ". Spread: " + DoubleToString(spread, 1));
   return true;
}

void ExecuteTrade(string pair, string signal, double atr) {
   int idx = ArraySearchString(dynamicPairList, pair);
   if (idx < 0) {
      Log("Invalid symbol index for trade execution: " + pair);
      return;
   }
   if (tradesPerPair[idx] >= (int)(MaxPairExposure_Pct / 100.0 * MaxOpenTrades)) {
      Log("Max pair exposure reached for " + pair + ": " + IntegerToString(tradesPerPair[idx]));
      return;
   }
   string comment = "FXJEFE_" + signal + "_" + TimeToString(TimeCurrent(), TIME_MINUTES);
   if (signal == "buy") {
      double price = SymbolInfoDouble(pair, SYMBOL_ASK);
      double sl = price - 2 * atr;
      double tp = price + 4 * atr;
      double lotSize = CalculateLotSize(pair, sl, price, ORDER_TYPE_BUY, atr);
      if (trade.Buy(lotSize, pair, price, sl, tp, comment)) {
         Log("Buy trade executed: " + pair + ", Lot: " + DoubleToString(lotSize, 2) + ", Comment: " + comment);
         tradesPerPair[idx]++;
         LogTradeOpen(trade.ResultOrder(), pair, "buy", lotSize, price, sl, tp);
      } else {
         Log("Buy trade failed for " + pair + ": " + IntegerToString(GetLastError()));
      }
   } else if (signal == "sell") {
      double price = SymbolInfoDouble(pair, SYMBOL_BID);
      double sl = price + 2 * atr;
      double tp = price - 4 * atr;
      double lotSize = CalculateLotSize(pair, sl, price, ORDER_TYPE_SELL, atr);
      if (trade.Sell(lotSize, pair, price, sl, tp, comment)) {
         Log("Sell trade executed: " + pair + ", Lot: " + DoubleToString(lotSize, 2) + ", Comment: " + comment);
         tradesPerPair[idx]++;
         LogTradeOpen(trade.ResultOrder(), pair, "sell", lotSize, price, sl, tp);
      } else {
         Log("Sell trade failed for " + pair + ": " + IntegerToString(GetLastError()));
      }
   }
}

void ManageOpenTrades() {
   for (int i = 0; i < PositionsTotal(); i++) {
      ulong ticket = PositionGetTicket(i);
      if (!PositionSelectByTicket(ticket)) {
         Log("Failed to select position by ticket: " + IntegerToString(ticket));
         continue;
      }
      string pair = PositionGetString(POSITION_SYMBOL);
      double openPrice, currentPrice, tp, sl;
      PositionGetDouble(POSITION_PRICE_OPEN, openPrice);
      PositionGetDouble(POSITION_TP, tp);
      PositionGetDouble(POSITION_SL, sl);
      long positionType = PositionGetInteger(POSITION_TYPE);
      currentPrice = positionType == POSITION_TYPE_BUY ? SymbolInfoDouble(pair, SYMBOL_BID) : SymbolInfoDouble(pair, SYMBOL_ASK);
      double profitPips = (currentPrice - openPrice) / SymbolInfoDouble(pair, SYMBOL_POINT);
      if (positionType == POSITION_TYPE_SELL) profitPips = -profitPips;

      if (profitPips >= PartialExitPips) {
         double lotSize;
         PositionGetDouble(POSITION_VOLUME, lotSize);
         double halfLot = lotSize / 2;
         if (trade.PositionClosePartial(ticket, halfLot)) {
            Log("Partial exit on ticket " + IntegerToString(ticket) + " at " + DoubleToString(currentPrice, 6));
            sl = openPrice;
            if (trade.PositionModify(ticket, sl, tp)) {
               Log("SL moved to breakeven for ticket " + IntegerToString(ticket));
            } else {
               Log("Failed to modify SL for ticket " + IntegerToString(ticket) + ": " + IntegerToString(GetLastError()));
            }
         } else {
            Log("Partial close failed for ticket " + IntegerToString(ticket) + ": " + IntegerToString(GetLastError()));
         }
      }

      if (profitPips >= TP2Pips) {
         double lotSize;
         PositionGetDouble(POSITION_VOLUME, lotSize);
         if (trade.PositionClosePartial(ticket, lotSize / 2)) {
            Log("TP2 exit on ticket " + IntegerToString(ticket) + " at " + DoubleToString(currentPrice, 6));
         } else {
            Log("TP2 close failed for ticket " + IntegerToString(ticket) + ": " + IntegerToString(GetLastError()));
         }
      }

      if (profitPips >= TPBEPips) {
         int idx = ArraySearchString(dynamicPairList, pair);
         if (idx >= 0) {
            double newSL = positionType == POSITION_TYPE_BUY ? currentPrice - cachedATR[idx][1] : currentPrice + cachedATR[idx][1];
            if ((positionType == POSITION_TYPE_BUY && newSL > sl) || (positionType == POSITION_TYPE_SELL && newSL < sl)) {
               if (trade.PositionModify(ticket, newSL, tp)) {
                  Log("Trailing SL updated for ticket " + IntegerToString(ticket) + " to " + DoubleToString(newSL, 6));
               } else {
                  Log("Failed to update trailing SL for ticket " + IntegerToString(ticket) + ": " + IntegerToString(GetLastError()));
               }
            }
         }
      }
      
      // Never accept losses - close immediately if in loss
      if (profitPips < 0) {
         if (trade.PositionClose(ticket)) {
            Log("Immediate close due to loss for ticket " + IntegerToString(ticket));
            double profit = PositionGetDouble(POSITION_PROFIT);
            double closePrice = positionType == POSITION_TYPE_BUY ? SymbolInfoDouble(pair, SYMBOL_BID) : SymbolInfoDouble(pair, SYMBOL_ASK);
            LogTradeOutcome(ticket, profit, closePrice);
         } else {
            Log("Failed to close losing trade ticket " + IntegerToString(ticket) + ": " + IntegerToString(GetLastError()));
         }
      }
   }
}

// --- Indicator and Signal Processing ---

void CalculateIndicators(string pair, int idx, ENUM_TIMEFRAME timeframe, int tfIdx) {
   double atr[1], emaFast[1], emaSlow[1], rsi[1], macd[1], macdSignal[1], bbUpper[1], bbLower[1];
   double roc[1], stochastic[1], cci[1], wpr[1], momentum[1], adx[1], rvi[1], obv[1], ad[1];
   double supertrend[1], hma[1], tenkan[1], sar[1], dpo[1], vwap[1], volOsc[1], chaikin[1];

   if (atrHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(atrHandles[idx][tfIdx], 0, 0, 1, atr) <= 0) {
      Log("Failed to copy ATR for " + pair + " on " + EnumToString(timeframe));
      atr[0] = 0.0;
   }
   if (emaFastHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(emaFastHandles[idx][tfIdx], 0, 0, 1, emaFast) <= 0) {
      Log("Failed to copy EMA Fast for " + pair + " on " + EnumToString(timeframe));
      emaFast[0] = 0.0;
   }
   if (emaSlowHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(emaSlowHandles[idx][tfIdx], 0, 0, 1, emaSlow) <= 0) {
      Log("Failed to copy EMA Slow for " + pair + " on " + EnumToString(timeframe));
      emaSlow[0] = 0.0;
   }
   if (rsiHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(rsiHandles[idx][tfIdx], 0, 0, 1, rsi) <= 0) {
      Log("Failed to copy RSI for " + pair + " on " + EnumToString(timeframe));
      rsi[0] = 50.0; // Neutral default
   }
   if (macdHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(macdHandles[idx][tfIdx], 0, 0, 1, macd) <= 0 || CopyBuffer(macdHandles[idx][tfIdx], 1, 0, 1, macdSignal) <= 0) {
      Log("Failed to copy MACD for " + pair + " on " + EnumToString(timeframe));
      macd[0] = 0.0; macdSignal[0] = 0.0;
   }
   if (bandsHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(bandsHandles[idx][tfIdx], 1, 0, 1, bbUpper) <= 0 || CopyBuffer(bandsHandles[idx][tfIdx], 2, 0, 1, bbLower) <= 0) {
      Log("Failed to copy Bollinger Bands for " + pair + " on " + EnumToString(timeframe));
      bbUpper[0] = 0.0; bbLower[0] = 0.0;
   }
   if (rocHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(rocHandles[idx][tfIdx], 0, 0, 1, roc) <= 0) {
      Log("Failed to copy ROC for " + pair + " on " + EnumToString(timeframe));
      roc[0] = 0.0;
   }
   if (stochasticHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(stochasticHandles[idx][tfIdx], 0, 0, 1, stochastic) <= 0) {
      Log("Failed to copy Stochastic for " + pair + " on " + EnumToString(timeframe));
      stochastic[0] = 50.0; // Neutral default
   }
   if (cciHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(cciHandles[idx][tfIdx], 0, 0, 1, cci) <= 0) {
      Log("Failed to copy CCI for " + pair + " on " + EnumToString(timeframe));
      cci[0] = 0.0;
   }
   if (wprHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(wprHandles[idx][tfIdx], 0, 0, 1, wpr) <= 0) {
      Log("Failed to copy Williams %R for " + pair + " on " + EnumToString(timeframe));
      wpr[0] = -50.0; // Neutral default
   }
   if (momentumHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(momentumHandles[idx][tfIdx], 0, 0, 1, momentum) <= 0) {
      Log("Failed to copy Momentum for " + pair + " on " + EnumToString(timeframe));
      momentum[0] = 100.0; // Neutral default
   }
   if (adxHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(adxHandles[idx][tfIdx], 0, 0, 1, adx) <= 0) {
      Log("Failed to copy ADX for " + pair + " on " + EnumToString(timeframe));
      adx[0] = 20.0; // Neutral default
   }
   if (rviHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(rviHandles[idx][tfIdx], 0, 0, 1, rvi) <= 0) {
      Log("Failed to copy RVI for " + pair + " on " + EnumToString(timeframe));
      rvi[0] = 0.0;
   }
   if (obvHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(obvHandles[idx][tfIdx], 0, 0, 1, obv) <= 0) {
      Log("Failed to copy OBV for " + pair + " on " + EnumToString(timeframe));
      obv[0] = 0.0;
   }
   if (adHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(adHandles[idx][tfIdx], 0, 0, 1, ad) <= 0) {
      Log("Failed to copy AD for " + pair + " on " + EnumToString(timeframe));
      ad[0] = 0.0;
   }
   if (supertrendHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(supertrendHandles[idx][tfIdx], 0, 0, 1, supertrend) <= 0) {
      Log("Failed to copy Supertrend for " + pair + " on " + EnumToString(timeframe));
      supertrend[0] = 0.0;
   }
   if (hmaHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(hmaHandles[idx][tfIdx], 0, 0, 1, hma) <= 0) {
      Log("Failed to copy HMA for " + pair + " on " + EnumToString(timeframe));
      hma[0] = 0.0;
   }
   if (ichimokuHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(ichimokuHandles[idx][tfIdx], 0, 0, 1, tenkan) <= 0) {
      Log("Failed to copy Ichimoku Tenkan for " + pair + " on " + EnumToString(timeframe));
      tenkan[0] = 0.0;
   }
   if (sarHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(sarHandles[idx][tfIdx], 0, 0, 1, sar) <= 0) {
      Log("Failed to copy SAR for " + pair + " on " + EnumToString(timeframe));
      sar[0] = 0.0;
   }
   if (dpoHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(dpoHandles[idx][tfIdx], 0, 0, 1, dpo) <= 0) {
      Log("Failed to copy DPO for " + pair + " on " + EnumToString(timeframe));
      dpo[0] = 0.0;
   }
   if (vwapHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(vwapHandles[idx][tfIdx], 0, 0, 1, vwap) <= 0) {
      Log("Failed to copy VWAP for " + pair + " on " + EnumToString(timeframe));
      vwap[0] = 0.0;
   }
   if (volOscHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(volOscHandles[idx][tfIdx], 0, 0, 1, volOsc) <= 0) {
      Log("Failed to copy VolumeOsc for " + pair + " on " + EnumToString(timeframe));
      volOsc[0] = 0.0;
   }
   if (chaikinHandles[idx][tfIdx] == INVALID_HANDLE || CopyBuffer(chaikinHandles[idx][tfIdx], 0, 0, 1, chaikin) <= 0) {
      Log("Failed to copy Chaikin for " + pair + " on " + EnumToString(timeframe));
      chaikin[0] = 0.0;
   }

   double price = SymbolInfoDouble(pair, SYMBOL_BID);
   double ema_diff = emaFast[0] - emaSlow[0];
   double macd_diff = macd[0] - macdSignal[0];
   double bb_position = (bbUpper[0] - bbLower[0] > 0) ? (price - bbLower[0]) / (bbUpper[0] - bbLower[0]) : 0.0;
   double price_vwap_diff = price - vwap[0];
   double spread = (SymbolInfoDouble(pair, SYMBOL_ASK) - price) / SymbolInfoDouble(pair, SYMBOL_POINT);

   cachedIndicators[idx][0] = atr[0];
   cachedIndicators[idx][1] = ema_diff;
   cachedIndicators[idx][2] = rsi[0];
   cachedIndicators[idx][3] = macd_diff;
   cachedIndicators[idx][4] = vwap[0];
   cachedIndicators[idx][5] = price_vwap_diff;
   cachedIndicators[idx][6] = bb_position;
   cachedIndicators[idx][7] = roc[0];
   cachedIndicators[idx][8] = stochastic[0];
   cachedIndicators[idx][9] = cci[0];
   cachedIndicators[idx][10] = wpr[0];
   cachedIndicators[idx][11] = momentum[0];
   cachedIndicators[idx][12] = 0.0; // realized_vol placeholder
   cachedIndicators[idx][13] = chaikin[0];
   cachedIndicators[idx][14] = adx[0];
   cachedIndicators[idx][15] = rvi[0];
   cachedIndicators[idx][16] = obv[0];
   cachedIndicators[idx][17] = 0.0; // volume_delta placeholder
   cachedIndicators[idx][18] = ad[0];
   cachedIndicators[idx][19] = volOsc[0];
   cachedIndicators[idx][20] = supertrend[0];
   cachedIndicators[idx][21] = hma[0];
   cachedIndicators[idx][22] = tenkan[0];
   cachedIndicators[idx][23] = sar[0];
   cachedIndicators[idx][24] = dpo[0];
   cachedIndicators[idx][25] = spread;
   cachedIndicators[idx][26] = FetchSentiment(pair); // Real sentiment integration
   cachedATR[idx][tfIdx] = atr[0];
   Log("Indicators calculated for " + pair + " on " + EnumToString(timeframe));
}

double FetchSentiment(string pair) {
   string url = FetchSentiment_API_URL + "?symbol=" + pair;
   char data[], result[];
   string headers = "Content-Type: application/json\r\n" + (API_Key != "" ? "Authorization: Bearer " + API_Key + "\r\n" : "");
   string response_headers;
   int res = WebRequest("GET", url, headers, 10000, data, result, response_headers);
   if (res == 200) {
      string response = CharArrayToString(result);
      int pos = StringFind(response, "\"sentiment\":");
      if (pos >= 0) {
         pos += 12;
         int end = StringFind(response, "}", pos);
         double sentiment = StringToDouble(StringSubstr(response, pos, end - pos));
         Log("Fetched sentiment for " + pair + ": " + DoubleToString(sentiment, 2));
         return sentiment;
      }
      Log("Invalid sentiment response format for " + pair + ": " + response);
   } else {
      Log("Sentiment fetch failed for " + pair + ": HTTP " + IntegerToString(res));
   }
   Log("Using default sentiment 0.5 for " + pair + " due to fetch failure");
   return 0.5;
}

bool GetAISignal(string pair, string &signal, double &confidence) {
   int idx = ArraySearchString(dynamicPairList, pair);
   if (idx < 0) {
      Log("Invalid symbol index for GetAISignal: " + pair);
      return false;
   }
   double indicators[27];
   string time = TimeToString(TimeCurrent(), TIME_DATE|TIME_MINUTES|TIME_SECONDS);
   double price = SymbolInfoDouble(pair, SYMBOL_BID);
   if (price <= 0) {
      Log("Invalid price for " + pair + ": " + DoubleToString(price, 6));
      return false;
   }

   if (UseCSVIndicators) {
      CFileTxt file;
      string path = CsvPath("FXJEFE_Features.csv");
      // Shared read: the generator may have the file open while we read the latest row.
      int handle = file.Open(path, FILE_READ | FILE_TXT | FILE_COMMON | FILE_SHARE_READ | FILE_SHARE_WRITE);
      if (handle == INVALID_HANDLE) {
         Log("Failed to open CSV file " + path + ": " + IntegerToString(GetLastError()));
         return false;
      }
      // Latest row for THIS pair. The file holds rows for many symbols, so its last row is
      // usually another symbol. Rows may name the symbol without the broker suffix (EURUSD vs EURUSD.i).
      // Blank lines are skipped instead of ending the read.
      string wantBase = NormalizeSymbol(pair);
      string lastLine = "";
      int rows = 0;
      while (!file.IsEnding()) {
         string row = file.ReadString();
         if (StringLen(row) == 0) continue;
         rows++;
         string cols[];
         if (StringSplit(row, ',', cols) > 1 && NormalizeSymbol(cols[1]) == wantBase) lastLine = row;
      }
      file.Close();
      if (lastLine == "") {
         if (rows == 0) Log("Empty CSV file: " + path);
         else Log("No row for " + pair + " in " + path + " (" + IntegerToString(rows) + " rows read)");
         return false;
      }
      string values[];
      int splitCount = StringSplit(lastLine, ',', values);
      // The CSV may name the symbol without the broker suffix (EURUSD vs EURUSD.i).
      if (splitCount < 30 || NormalizeSymbol(values[1]) != NormalizeSymbol(pair)) {
         Log("Invalid CSV data for " + pair + ": Size=" + IntegerToString(splitCount) + ", Symbol=" + (splitCount > 1 ? values[1] : ""));
         return false;
      }
      time = values[0];
      price = StringToDouble(values[2]);
      for (int i = 0; i < 27; i++) {
         indicators[i] = StringToDouble(values[i + 3]);
         if (indicators[i] == 0.0 && values[i + 3] != "0.0" && values[i + 3] != "0") {
            Log("Invalid indicator value at index " + IntegerToString(i) + " for " + pair + ": " + values[i + 3]);
            return false;
         }
      }
      Log("Loaded indicators from CSV for " + pair);
   } else {
      CalculateIndicators(pair, idx, TF_M15, 1);
      for (int i = 0; i < 27; i++) {
         indicators[i] = cachedIndicators[idx][i];
      }
   }
   LogFeatures(pair, time, price, indicators);

   string original_signal, ltdm_signal;
   double original_confidence = 0.0, ltdm_confidence = 0.0;
   string request_body = "{"
   "\"symbol\":\"" + pair + "\","
   "\"price\":" + DoubleToString(price, 6) + ","
   "\"atr\":" + DoubleToString(indicators[0], 6) + ","
   "\"ema_diff\":" + DoubleToString(indicators[1], 6) + ","
   "\"rsi\":" + DoubleToString(indicators[2], 2) + ","
   "\"macd_diff\":" + DoubleToString(indicators[3], 6) + ","
   "\"vwap\":" + DoubleToString(indicators[4], 6) + ","
   "\"price_vwap_diff\":" + DoubleToString(indicators[5], 6) + ","
   "\"momentum\":" + DoubleToString(indicators[11], 2) + ","
   "\"volume_delta\":" + DoubleToString(indicators[17], 0) + ","
   "\"spread\":" + DoubleToString(indicators[25], 2) + ","
   "\"sentiment\":" + DoubleToString(indicators[26], 2) + "}";
   char post[], result[];
   StringToCharArray(request_body, post);
   string headers = "Content-Type: application/json\r\n" + (API_Key != "" ? "Authorization: Bearer " + API_Key + "\r\n" : "");
   string response_headers;

   int res = WebRequest("POST", AI_API_URL, headers, 10000, post, result, response_headers);
   if (res == 200) {
      string response = CharArrayToString(result);
      int pos = StringFind(response, "\"signal\":\"");
      if (pos >= 0) {
         pos += 10;
         int end = StringFind(response, "\"", pos);
         if (end >= 0) original_signal = StringSubstr(response, pos, end - pos);
      }
      pos = StringFind(response, "\"confidence\":");
      if (pos >= 0) {
         pos += 13;
         int end = StringFind(response, "}", pos);
         if (end >= 0) original_confidence = StringToDouble(StringSubstr(response, pos, end - pos));
      }
      if (original_signal != "" && original_confidence > 0) {
         Log("AI Signal from " + AI_API_URL + " for " + pair + ": " + original_signal + ", Confidence: " + DoubleToString(original_confidence, 2));
      } else {
         Log("Invalid AI signal response for " + pair);
         original_confidence = 0.0;
      }
   } else {
      Log("WebRequest failed for AI API: HTTP " + IntegerToString(res));
      original_confidence = 0.0;
   }

   res = WebRequest("POST", LTDM_API_URL, headers, 10000, post, result, response_headers);
   if (res == 200) {
      string response = CharArrayToString(result);
      int pos = StringFind(response, "\"signal\":\"");
      if (pos >= 0) {
         pos += 10;
         int end = StringFind(response, "\"", pos);
         if (end >= 0) ltdm_signal = StringSubstr(response, pos, end - pos);
      }
      pos = StringFind(response, "\"confidence\":");
      if (pos >= 0) {
         pos += 13;
         int end = StringFind(response, "}", pos);
         if (end >= 0) ltdm_confidence = StringToDouble(StringSubstr(response, pos, end - pos));
      }
      if (ltdm_signal != "" && ltdm_confidence > 0) {
         Log("LTDM Signal from " + LTDM_API_URL + " for " + pair + ": " + ltdm_signal + ", Confidence: " + DoubleToString(ltdm_confidence, 2));
      } else {
         Log("Invalid LTDM signal response for " + pair);
         ltdm_confidence = 0.0;
      }
   } else {
      Log("WebRequest failed for LTDM API: HTTP " + IntegerToString(res));
      ltdm_confidence = 0.0;
   }

   // Use the higher confidence signal
   if (original_confidence > ltdm_confidence) {
      signal = original_signal;
      confidence = original_confidence;
   } else {
      signal = ltdm_signal;
      confidence = ltdm_confidence;
   }
   
   // Only return true if we have a valid buy or sell signal
   if (signal == "buy" || signal == "sell") {
      Log("Selected signal for " + pair + ": " + signal + ", Confidence: " + DoubleToString(confidence, 2));
      return true;
   } else {
      Log("No valid buy/sell signal retrieved for " + pair);
      return false;
   }
}

bool LocalFilter(string pair, string signal) {
   int idx = ArraySearchString(dynamicPairList, pair);
   if (idx < 0) {
      Log("Invalid symbol index for local filter: " + pair);
      return false;
   }
   double rsi = cachedIndicators[idx][2];
   double macd_diff = cachedIndicators[idx][3];
   double adx = cachedIndicators[idx][14];
   double supertrend = cachedIndicators[idx][20];
   double stochastic = cachedIndicators[idx][8];

   bool primaryCondition = false;
   if (signal == "buy") {
      primaryCondition = rsi < 50 && macd_diff > 0 && adx > 25 && supertrend < SymbolInfoDouble(pair, SYMBOL_BID) && stochastic < 80;
   } else if (signal == "sell") {
      primaryCondition = rsi > 50 && macd_diff < 0 && adx > 25 && supertrend > SymbolInfoDouble(pair, SYMBOL_BID) && stochastic > 20;
   }

   if (!EnableMultiTimeframe || !primaryCondition) {
      Log("Local filter for " + pair + ": Signal=" + signal + ", Primary=" + (primaryCondition ? "True" : "False"));
      return primaryCondition;
   }

   CalculateIndicators(pair, idx, TF_M5, 0);
   CalculateIndicators(pair, idx, TF_H1, 2);
   double rsi_M5 = cachedIndicators[idx][2], rsi_H1 = cachedIndicators[idx][2];
   double macd_diff_M5 = cachedIndicators[idx][3], macd_diff_H1 = cachedIndicators[idx][3];
   bool mtfCondition = false;
   if (signal == "buy") {
      mtfCondition = rsi_M5 < 50 && macd_diff_M5 > 0 && rsi_H1 < 50 && macd_diff_H1 > 0;
   } else if (signal == "sell") {
      mtfCondition = rsi_M5 > 50 && macd_diff_M5 < 0 && rsi_H1 > 50 && macd_diff_H1 < 0;
   }
   Log("Local Filter for " + pair + ": Signal=" + signal + ", Primary=" + (primaryCondition ? "True" : "False") + ", MTF=" + (mtfCondition ? "True" : "False"));
   return primaryCondition && mtfCondition;
}

// --- Strategy Functions (Used as Filters Only) ---

double GetMomentumScore(string pair, int idx) {
   double momentum = cachedIndicators[idx][11]; // Momentum indicator
   double adx = cachedIndicators[idx][14];      // ADX for trend strength
   return momentum * (adx / 25.0);              // Normalized score
}

bool HasMicroBreakoutSignal(string pair, int idx) {
   if (!UseMicroBreakout) return true; // No filter if disabled
   if (!symbolInfo.Name(pair)) return false;
   double currentPrice = SymbolInfoDouble(pair, SYMBOL_BID);
   double filter = 0.3 * cachedATR[idx][1];
   MqlDateTime timeStruct;
   TimeToStruct(TimeCurrent(), timeStruct);
   int hour = timeStruct.hour;
   if (hour >= 8 && hour < 17) { // Tokyo session assumed 8-17 GMT
      if (tokyoHigh[idx] == 0 || tokyoLow[idx] == 0) {
         double high[], low[];
         ArraySetAsSeries(high, true);
         ArraySetAsSeries(low, true);
         if (CopyHigh(pair, PERIOD_M15, 0, 32, high) > 0 && CopyLow(pair, PERIOD_M15, 0, 32, low) > 0) {
            tokyoHigh[idx] = high[0];
            tokyoLow[idx] = low[0];
            for (int j = 1; j < 32; j++) {
               tokyoHigh[idx] = MathMax(tokyoHigh[idx], high[j]);
               tokyoLow[idx] = MathMin(tokyoLow[idx], low[j]);
            }
         }
         return false;
      }
      if (currentPrice > tokyoHigh[idx] + filter || currentPrice < tokyoLow[idx] - filter) {
         return true;
      }
   }
   return false;
}

bool HasPullbackTrendSignal(string pair, int idx) {
   if (!UsePullbackTrend) return true; // No filter if disabled
   if (!symbolInfo.Name(pair)) return false;
   double price = SymbolInfoDouble(pair, SYMBOL_BID);
   double emaFast = cachedIndicators[idx][1] + price - cachedIndicators[idx][4]; // ema_diff + price - vwap approximates EMA
   double emaSlow = emaFast - cachedIndicators[idx][1];
   double adx = cachedIndicators[idx][14];
   if (adx < 25) return false; // Require strong trend

   if ((emaFast > emaSlow && price < emaFast) || (emaFast < emaSlow && price > emaFast)) {
      return true;
   }
   return false;
}

// --- Risk Management Functions ---

double CalculateVaR() {
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if (equity <= 0) return 0.0;
   double totalRisk = 0.0;
   for (int i = 0; i < PositionsTotal(); i++) {
      if (positionInfo.SelectByTicket(PositionGetTicket(i))) {
         string sym = positionInfo.Symbol();
         int idx = ArraySearchString(dynamicPairList, sym);
         if (idx >= 0 && symbolInfo.Name(sym)) {
            totalRisk += positionInfo.Volume() * cachedATR[idx][1] * SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
         }
      }
   }
   return (totalRisk / equity) * 100.0;
}

double CalculateTrueLeverage(double additionalLots, string pair) {
   if (!symbolInfo.Name(pair)) return 0.0;
   double marginUsed = AccountInfoDouble(ACCOUNT_MARGIN);
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double contractSize = symbolInfo.ContractSize();
   double tickValue = symbolInfo.TickValue();
   double additionalMargin = additionalLots * contractSize * SymbolInfoDouble(pair, SYMBOL_BID) / tickValue;
   return (marginUsed + additionalMargin) / equity;
}

bool CheckCorrelationLimit(FXJEFE_CandidateTrade &candidate) {
   for (int i = 0; i < PositionsTotal(); i++) {
      if (positionInfo.SelectByTicket(PositionGetTicket(i))) {
         string existingPair = positionInfo.Symbol();
         if (existingPair != candidate.pair) {
            double corr = CalculatePairCorrelation(candidate.pair, existingPair, 20);
            if (MathAbs(corr) > MaxCorrelation) {
               Log("Trade rejected: High correlation (" + DoubleToString(corr, 2) + ") between " + candidate.pair + " and " + existingPair);
               return false;
            }
         }
      }
   }
   return true;
}

double CalculatePairCorrelation(string pair1, string pair2, int period) {
   double prices1[], prices2[];
   ArraySetAsSeries(prices1, true);
   ArraySetAsSeries(prices2, true);
   if (CopyClose(pair1, PERIOD_M15, 0, period, prices1) < period || 
       CopyClose(pair2, PERIOD_M15, 0, period, prices2) < period) {
      Log("Failed to copy prices for correlation: " + pair1 + " and " + pair2);
      return 0.0;
   }
   double corr;
   if (!MathCorrelationPearson(prices1, prices2, corr)) {
      Log("Correlation calculation failed for " + pair1 + " and " + pair2);
      return 0.0;
   }
   return corr;
}

// --- Event Handlers ---

int OnInit() {
   if (!CheckSecurityKey()) {
      return INIT_FAILED;
   }
   g_initialBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   g_maxBalance = g_initialBalance;
   g_dailyStartEquity = g_initialBalance;

   // Initialize dynamicPairList
   string tempPairs[] = {"EURUSD", "EURUSD.r", "USDJPY", "XAUUSD", "AUDUSD", "GBPUSD.r", "USDCAD.r", "USDJPY.r", "XAUUSD.r", "AUDUSD.r", "GBPUSD.r", "USDCAD.r"};
   ArrayResize(dynamicPairList, ArraySize(tempPairs));
   ArrayCopy(dynamicPairList, tempPairs);
   totalPairs = ArraySize(dynamicPairList);

   RemoveDuplicateSymbols();
   ValidateDynamicPairList();
   if (totalPairs == 0) {
      Log("No valid symbols after validation. Initialization failed.");
      return INIT_FAILED;
   }
   ArrayResize(cachedATR, totalPairs);
   ArrayResize(cachedPrice, totalPairs);
   ArrayResize(cachedIndicators, totalPairs);
   ArrayResize(tradesPerPair, totalPairs);
   ArrayFill(tradesPerPair, 0, totalPairs, 0);
   ArrayResize(last_good_signal, totalPairs);
   ArrayResize(last_api_call, totalPairs);
   ArrayResize(tokyoHigh, totalPairs);
   ArrayResize(tokyoLow, totalPairs);
   ArrayResize(garchVolatility, totalPairs);
   ArrayResize(lastPrice, totalPairs);
   for (int i = 0; i < totalPairs; i++) {
      last_good_signal[i] = "";
      last_api_call[i] = 0;
      tokyoHigh[i] = 0;
      tokyoLow[i] = 0;
      garchVolatility[i] = 0;
      lastPrice[i] = 0;
   }

   if (!UseCSVIndicators) {
      ArrayResize(atrHandles, totalPairs);
      ArrayResize(emaFastHandles, totalPairs);
      ArrayResize(emaSlowHandles, totalPairs);
      ArrayResize(rsiHandles, totalPairs);
      ArrayResize(macdHandles, totalPairs);
      ArrayResize(bandsHandles, totalPairs);
      ArrayResize(rocHandles, totalPairs);
      ArrayResize(stochasticHandles, totalPairs);
      ArrayResize(cciHandles, totalPairs);
      ArrayResize(wprHandles, totalPairs);
      ArrayResize(momentumHandles, totalPairs);
      ArrayResize(adxHandles, totalPairs);
      ArrayResize(rviHandles, totalPairs);
      ArrayResize(obvHandles, totalPairs);
      ArrayResize(adHandles, totalPairs);
      ArrayResize(supertrendHandles, totalPairs);
      ArrayResize(hmaHandles, totalPairs);
      ArrayResize(ichimokuHandles, totalPairs);
      ArrayResize(sarHandles, totalPairs);
      ArrayResize(dpoHandles, totalPairs);
      ArrayResize(vwapHandles, totalPairs);
      ArrayResize(volOscHandles, totalPairs);
      ArrayResize(chaikinHandles, totalPairs);

      ENUM_TIMEFRAMES timeframes[] = {PERIOD_M5, PERIOD_M15, PERIOD_H1};
      for (int i = 0; i < totalPairs; i++) {
         string pair = dynamicPairList[i];
         for (int tf = 0; tf < 3; tf++) {
            atrHandles[i][tf] = iATR(pair, timeframes[tf], ATR_Period);
            emaFastHandles[i][tf] = iMA(pair, timeframes[tf], 12, 0, MODE_EMA, PRICE_CLOSE);
            emaSlowHandles[i][tf] = iMA(pair, timeframes[tf], 26, 0, MODE_EMA, PRICE_CLOSE);
            rsiHandles[i][tf] = iRSI(pair, timeframes[tf], 10, PRICE_CLOSE);
            macdHandles[i][tf] = iMACD(pair, timeframes[tf], 9, 21, 7, PRICE_CLOSE);
            bandsHandles[i][tf] = iBands(pair, timeframes[tf], 20, 0, 2, PRICE_CLOSE);
            rocHandles[i][tf] = iCustom(pair, timeframes[tf], "ROC", 14);
            stochasticHandles[i][tf] = iStochastic(pair, timeframes[tf], 14, 3, 3, MODE_SMA, STO_LOWHIGH);
            cciHandles[i][tf] = iCCI(pair, timeframes[tf], 14, PRICE_TYPICAL);
            wprHandles[i][tf] = iWPR(pair, timeframes[tf], 14);
            momentumHandles[i][tf] = iMomentum(pair, timeframes[tf], 14, PRICE_CLOSE);
            adxHandles[i][tf] = iADX(pair, timeframes[tf], 14);
            rviHandles[i][tf] = iRVI(pair, timeframes[tf], 10);
            obvHandles[i][tf] = iOBV(pair, timeframes[tf], VOLUME_TICK);
            adHandles[i][tf] = iAD(pair, timeframes[tf], VOLUME_TICK);
            supertrendHandles[i][tf] = iCustom(pair, timeframes[tf], "SuperTrend");
            hmaHandles[i][tf] = iCustom(pair, timeframes[tf], "HullMA");
            ichimokuHandles[i][tf] = iIchimoku(pair, timeframes[tf], 9, 26, 52);
            sarHandles[i][tf] = iSAR(pair, timeframes[tf], 0.02, 0.2);
            dpoHandles[i][tf] = iCustom(pair, timeframes[tf], "DPO");
            vwapHandles[i][tf] = iCustom(pair, timeframes[tf], "VWAP");
            volOscHandles[i][tf] = iCustom(pair, timeframes[tf], "VolumeOsc");
            chaikinHandles[i][tf] = iCustom(pair, timeframes[tf], "Chaikin");

            if (atrHandles[i][tf] == INVALID_HANDLE || emaFastHandles[i][tf] == INVALID_HANDLE ||
                emaSlowHandles[i][tf] == INVALID_HANDLE || rsiHandles[i][tf] == INVALID_HANDLE ||
                macdHandles[i][tf] == INVALID_HANDLE || bandsHandles[i][tf] == INVALID_HANDLE ||
                dpoHandles[i][tf] == INVALID_HANDLE || vwapHandles[i][tf] == INVALID_HANDLE ||
                volOscHandles[i][tf] == INVALID_HANDLE || chaikinHandles[i][tf] == INVALID_HANDLE) {
               Log("Indicator initialization failed for " + pair + " on " + EnumToString(timeframes[tf]));
               return INIT_FAILED;
            }
         }
      }
      Log("Indicators initialized for " + IntegerToString(totalPairs) + " pairs across 3 timeframes.");
   }

   EventSetTimer(60);
   Log("EA Initialized Successfully");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason) {
   if (!UseCSVIndicators) {
      for (int i = 0; i < totalPairs; i++) {
         for (int tf = 0; tf < 3; tf++) {
            IndicatorRelease(atrHandles[i][tf]);
            IndicatorRelease(emaFastHandles[i][tf]);
            IndicatorRelease(emaSlowHandles[i][tf]);
            IndicatorRelease(rsiHandles[i][tf]);
            IndicatorRelease(macdHandles[i][tf]);
            IndicatorRelease(bandsHandles[i][tf]);
            IndicatorRelease(rocHandles[i][tf]);
            IndicatorRelease(stochasticHandles[i][tf]);
            IndicatorRelease(cciHandles[i][tf]);
            IndicatorRelease(wprHandles[i][tf]);
            IndicatorRelease(momentumHandles[i][tf]);
            IndicatorRelease(adxHandles[i][tf]);
            IndicatorRelease(rviHandles[i][tf]);
            IndicatorRelease(obvHandles[i][tf]);
            IndicatorRelease(adHandles[i][tf]);
            IndicatorRelease(supertrendHandles[i][tf]);
            IndicatorRelease(hmaHandles[i][tf]);
            IndicatorRelease(ichimokuHandles[i][tf]);
            IndicatorRelease(sarHandles[i][tf]);
            IndicatorRelease(dpoHandles[i][tf]);
            IndicatorRelease(vwapHandles[i][tf]);
            IndicatorRelease(volOscHandles[i][tf]);
            IndicatorRelease(chaikinHandles[i][tf]);
         }
      }
      Log("Released all indicator handles.");
   }
   EventKillTimer();
   Log("EA Deinitialized. Reason: " + IntegerToString(reason));
}

void OnTimer() {
   if (!InputAllowTrading || g_profitTargetReached || dailyLossExceeded || !IsTradingAllowedNow() || !tradingEnabled) {
      Log("Trading disabled: AllowTrading=" + (InputAllowTrading ? "True" : "False") + 
          ", ProfitTargetReached=" + (g_profitTargetReached ? "True" : "False") + 
          ", DailyLossExceeded=" + (dailyLossExceeded ? "True" : "False") + 
          ", TradingSession=" + (IsTradingAllowedNow() ? "True" : "False") +
          ", TradingEnabled=" + (tradingEnabled ? "True" : "False"));
      return;
   }

   UpdateGARCHVolatility();

   for (int i = 0; i < totalPairs; i++) {
      string pair = dynamicPairList[i];
      
      // Only proceed if we have valid price data
      double price = SymbolInfoDouble(pair, SYMBOL_BID);
      if (price <= 0) continue;
      
      // Calculate indicators
      if (!UseCSVIndicators) {
         CalculateIndicators(pair, i, TF_M15, 1);
      }
      
      // Get AI signal
      string signal;
      double confidence;
      if (GetAISignal(pair, signal, confidence) && confidence >= ConfidenceThreshold && 
          LocalFilter(pair, signal) && 
          HasMicroBreakoutSignal(pair, i) && 
          HasPullbackTrendSignal(pair, i)) {
          
         // Only proceed with trade if we have a valid buy or sell signal
         if (signal == "buy" || signal == "sell") {
            double atr = cachedATR[i][1];
            
            // Calculate SL and TP
            double sl, tp;
            if (signal == "buy") {
               sl = price - 2 * atr;
               tp = price + 4 * atr;
            } else {
               sl = price + 2 * atr;
               tp = price - 4 * atr;
            }
            
            // Calculate lot size
            double lotSize = CalculateLotSize(pair, sl, price, signal == "buy" ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, atr);
            
            // Check liquidity
            if (CheckLiquidity(pair)) {
               // Execute trade
               ExecuteTrade(pair, signal, atr);
            }
         }
      }
   }
}

void OnTick() {
   // Call GenerateFeatures.py on every tick
   string cmd = "cmd /c \"python C:\\Users\\nikod\\Documents\\FXJEFE_Project\\GenerateFeatures.py " + _Symbol + "\"";
   
   // Manage open trades
   ManageOpenTrades();
   
   // Daily reset
   if (TimeCurrent() >= g_lastDayReset + 86400) {
      g_dailyStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
      g_lastDayReset = TimeCurrent();
      dailyLossExceeded = false;
      g_dailyTradesCount = 0;
      ArrayFill(tradesPerPair, 0, totalPairs, 0);
      Log("Daily reset performed. Start Equity: " + DoubleToString(g_dailyStartEquity, 2));
   }

   // Check profit target
   if (!g_profitTargetReached && CheckProfitTarget()) {
      CloseAllTrades();
      g_profitTargetReached = true;
      Log("Profit target reached. All trades closed.");
   }

   // Check daily loss limit
   double currentEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   double dailyLossPct = (g_dailyStartEquity - currentEquity) / g_initialBalance * 100;
   if (dailyLossPct > CircuitBreakerDrop_Pct) {
      dailyLossExceeded = true;
      Log("Daily loss limit exceeded: " + DoubleToString(dailyLossPct, 2) + "%. Trading stopped.");
   }
}
//+------------------------------------------------------------------+
