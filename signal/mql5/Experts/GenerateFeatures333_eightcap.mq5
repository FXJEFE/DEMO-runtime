//+------------------------------------------------------------------+
//| GenerateFeatures333_eightcap.mq5                                 |
//| Copy of GenerateFeatures333.mq5 (the original is unchanged).     |
//|                                                                  |
//| Differences from the original:                                   |
//|  - Expert Advisor on a timer (every TimerSeconds), not a one-shot|
//|    script. It PLACES NO ORDERS: no trade code is included.       |
//|  - Uses this terminal's prices only and writes its own file:     |
//|      Common\Files\<broker>\FXJEFE_Features.csv                   |
//|    <broker> = first word of the account company (Eightcap, FTMO),|
//|    so two terminals on one PC never share a file.                |
//|  - A symbol whose indicators are not calculated yet is skipped   |
//|    and retried each round; no fallback values are written.       |
//|  - Columns in the order G-Top777Amen_suffix reads:               |
//|      time,symbol,price + 27 indicators (30 columns).             |
//|  - Symbols resolved to the broker's names (EURUSD -> EURUSD.i).  |
//|  - The file holds the latest row per symbol and is replaced in   |
//|    one move after each round, then closed: no lock is held.      |
//|  - Every Copy* call must return the full count; partial history  |
//|    used to index past the end of the arrays.                     |
//|  - DPO is calculated here instead of iCustom("DPO").             |
//|  - A value that prints as zero is written as "0", which is what  |
//|    G-Top accepts as a real zero.                                 |
//+------------------------------------------------------------------+
#property copyright "NikoFXjefe"
#property link      "https://nikofxjefe.no"
#property version   "5.04"
#property description "Per-broker feature file for G-Top777Amen_suffix. Places no orders."

#include <Math\Stat\Math.mqh>

// Same indicator inputs as GenerateFeatures333
input ENUM_TIMEFRAMES Timeframe = PERIOD_D1; // Timeframe (D1 for AI model, M15 for strategies)
input int ATR_Period = 14;
input int EMA_Fast_Period = 12;
input int EMA_Slow_Period = 26;
input int RSI_Period = 14;
input int BB_Period = 20;
input double BB_Deviation = 2.0;
input int VWAP_Period = 48;
input int Stochastic_K = 5;
input int Stochastic_D = 3;
input int Stochastic_Slow = 3;
input int MACD_Fast = 12;
input int MACD_Slow = 26;
input int MACD_Signal = 9;
input int ROC_Period = 10;
input int CCI_Period = 14;
input int Williams_Period = 14;
input int Momentum_Period = 14;
input int RV_Period = 14;
input int Chaikin_Period = 14;
input int ADX_Period = 14;
input int RVI_Period = 14;
input int Volume_Delta_Period = 14;
input int AD_Period = 14;
input int Vol_Osc_Fast_Period = 14;
input int Vol_Osc_Slow_Period = 28;
input int Supertrend_Period = 10;
input double Supertrend_Multiplier = 3.0;
input int HMA_Period = 9;
input int Ichimoku_Tenkan_Period = 9;
input double SAR_Step = 0.02;
input double SAR_Maximum = 0.2;
input int DPO_Period = 20;
// New in this copy
input int    TimerSeconds = 60;           // Seconds between feature rounds
input string FEATURE_FOLDER = "auto";     // Subfolder of MT5 Common\Files; "auto" = this account's broker (Eightcap, FTMO, ...), as G-Top777Amen_suffix CSV_FOLDER reads it
input bool   KeepHistory  = true;         // Also append every round to FXJEFE_Features_history.csv

string wanted[] = {"EURUSD","USDJPY","XAUUSD","AUDUSD","GBPUSD","USDCAD","BTCUSD","ETHUSD","XRPUSD"};
string symbols[];
int atr_h[], ema_fast_h[], ema_slow_h[], rsi_h[], bb_h[], stoch_h[], macd_h[], adx_h[];
int cci_h[], willr_h[], obv_h[], sar_h[], rvi_h[], ichi_h[];
double st_last[];
bool   st_up[];
bool   waiting[];   // symbol skipped last round; its "waiting" message is logged once until it recovers

const string HEADER = "time,symbol,price,atr,ema_diff,rsi,macd_diff,vwap,price_vwap_diff,bb_position,roc,"
                      "stochastic,cci,williams,momentum,realized_vol,chaikin_vol,adx,rvi,obv,volume_delta,"
                      "ad_line,vol_osc,supertrend,hma,ichimoku_tenkan,sar,dpo,spread,sentiment";

void Log(string message)
{
   Print("[GenerateFeatures_eightcap] ", TimeToString(TimeCurrent(), TIME_DATE|TIME_MINUTES|TIME_SECONDS), " - ", message);
}

// --- Broker symbol names (same rules as G-Top777Amen_suffix) ---
string NormalizeSymbol(string symbol)
{
   string s = symbol;
   StringTrimLeft(s);
   StringTrimRight(s);
   int n = StringLen(s);
   for(int i = 1; i < n; i++)
   {
      ushort c = StringGetCharacter(s, i);
      if(c == '.' || c == '-' || c == '_' || c == '#' || c == '!' || c == '+') { s = StringSubstr(s, 0, i); break; }
   }
   n = StringLen(s);
   int end = n;
   while(end > 0)
   {
      ushort c = StringGetCharacter(s, end - 1);
      if(c >= 'a' && c <= 'z') end--;
      else break;
   }
   if(end < n && end >= 3)
   {
      string root = StringSubstr(s, 0, end);
      string upper = root;
      StringToUpper(upper);
      if(upper == root) s = root;
   }
   StringToUpper(s);
   return s;
}

string ResolveBrokerSymbol(string want)
{
   bool isCustom = false;
   if(SymbolExist(want, isCustom)) return want;
   string base = NormalizeSymbol(want);
   if(SymbolExist(base, isCustom)) return base;
   if(SymbolExist(base + ".i", isCustom)) return base + ".i";
   string best = "";
   int total = SymbolsTotal(false);
   for(int i = 0; i < total; i++)
   {
      string name = SymbolName(i, false);
      if(NormalizeSymbol(name) != base) continue;
      if(best == "" || StringLen(name) < StringLen(best) || (StringLen(name) == StringLen(best) && name < best)) best = name;
   }
   return best;
}

// Folder named after this account's broker: first word of the account company
// ("Eightcap Global Limited" -> "Eightcap", "FTMO Global Markets Ltd" -> "FTMO").
// Common\Files is shared by every terminal on this PC, so each broker writes its own folder.
// Same rule as BrokerFolder() in G-Top777Amen_suffix.
string BrokerFolder()
{
   string src = AccountInfoString(ACCOUNT_COMPANY);
   string out = "";
   for(int i = 0; i < StringLen(src); i++)
   {
      ushort c = StringGetCharacter(src, i);
      bool alnum = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9');
      if(!alnum)
      {
         if(out != "") break;
         continue;
      }
      out += ShortToString(c);
   }
   return out == "" ? "Unknown" : out;
}

// "auto" (or empty, or an absolute path, which MT5 cannot open) means BrokerFolder().
string OutFolder()
{
   string dir = FEATURE_FOLDER;
   StringTrimLeft(dir);
   StringTrimRight(dir);
   StringReplace(dir, "/", "\\");
   if(dir == "" || dir == "auto" || StringFind(dir, ":") >= 0 || StringSubstr(dir, 0, 2) == "\\\\") dir = BrokerFolder();
   while(StringLen(dir) > 0 && StringGetCharacter(dir, 0) == '\\') dir = StringSubstr(dir, 1);
   while(StringLen(dir) > 0 && StringGetCharacter(dir, StringLen(dir) - 1) == '\\') dir = StringSubstr(dir, 0, StringLen(dir) - 1);
   if(dir == "") dir = BrokerFolder();
   return dir;
}

string OutPath(string fileName)
{
   return OutFolder() + "\\" + fileName;
}

// A value that prints as zero is written as "0" (G-Top rejects "0.00000000" as invalid).
string Num(double v, int digits)
{
   if(!MathIsValidNumber(v)) v = 0.0;
   string s = DoubleToString(v, digits);
   if(StringToDouble(s) == 0.0) return "0";
   return s;
}

// --- Lifecycle ---
int OnInit()
{
   ArrayResize(symbols, 0);
   for(int k = 0; k < ArraySize(wanted); k++)
   {
      string s = ResolveBrokerSymbol(wanted[k]);
      if(s == "") { Log("Not on this server in any suffix form: " + wanted[k]); continue; }
      if(!SymbolSelect(s, true)) { Log("Cannot add to Market Watch: " + s); continue; }
      if(s != wanted[k]) Log("Symbol " + wanted[k] + " -> " + s);
      int m = ArraySize(symbols);
      ArrayResize(symbols, m + 1);
      symbols[m] = s;
   }
   int n = ArraySize(symbols);
   if(n == 0) { Log("No symbols available. Not starting."); return INIT_FAILED; }

   ArrayResize(atr_h, n);  ArrayResize(ema_fast_h, n); ArrayResize(ema_slow_h, n); ArrayResize(rsi_h, n);
   ArrayResize(bb_h, n);   ArrayResize(stoch_h, n);    ArrayResize(macd_h, n);     ArrayResize(adx_h, n);
   ArrayResize(cci_h, n);  ArrayResize(willr_h, n);    ArrayResize(obv_h, n);      ArrayResize(sar_h, n);
   ArrayResize(rvi_h, n);  ArrayResize(ichi_h, n);
   ArrayResize(st_last, n); ArrayInitialize(st_last, 0.0);
   ArrayResize(st_up, n);   ArrayInitialize(st_up, false);

   for(int i = 0; i < n; i++)
   {
      string sym = symbols[i];
      atr_h[i]      = iATR(sym, Timeframe, ATR_Period);
      ema_fast_h[i] = iMA(sym, Timeframe, EMA_Fast_Period, 0, MODE_EMA, PRICE_CLOSE);
      ema_slow_h[i] = iMA(sym, Timeframe, EMA_Slow_Period, 0, MODE_EMA, PRICE_CLOSE);
      rsi_h[i]      = iRSI(sym, Timeframe, RSI_Period, PRICE_CLOSE);
      bb_h[i]       = iBands(sym, Timeframe, BB_Period, 0, BB_Deviation, PRICE_CLOSE);
      stoch_h[i]    = iStochastic(sym, Timeframe, Stochastic_K, Stochastic_D, Stochastic_Slow, MODE_SMA, STO_LOWHIGH);
      macd_h[i]     = iMACD(sym, Timeframe, MACD_Fast, MACD_Slow, MACD_Signal, PRICE_CLOSE);
      adx_h[i]      = iADX(sym, Timeframe, ADX_Period);
      cci_h[i]      = iCCI(sym, Timeframe, CCI_Period, PRICE_TYPICAL);
      willr_h[i]    = iWPR(sym, Timeframe, Williams_Period);
      obv_h[i]      = iOBV(sym, Timeframe, VOLUME_TICK);
      sar_h[i]      = iSAR(sym, Timeframe, SAR_Step, SAR_Maximum);
      rvi_h[i]      = iRVI(sym, Timeframe, RVI_Period);
      ichi_h[i]     = iIchimoku(sym, Timeframe, Ichimoku_Tenkan_Period, 26, 52);
   }
   ArrayResize(waiting, n); ArrayInitialize(waiting, false);
   EventSetTimer(MathMax(10, TimerSeconds));
   Log("Started for " + IntegerToString(n) + " symbols on " + EnumToString(Timeframe) +
       ". Writing Common\\Files\\" + OutPath("FXJEFE_Features.csv") + " every " +
       IntegerToString(MathMax(10, TimerSeconds)) + " s. This EA places no orders.");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   for(int i = 0; i < ArraySize(symbols); i++)
   {
      int hs[] = {atr_h[i], ema_fast_h[i], ema_slow_h[i], rsi_h[i], bb_h[i], stoch_h[i], macd_h[i], adx_h[i],
                  cci_h[i], willr_h[i], obv_h[i], sar_h[i], rvi_h[i], ichi_h[i]};
      for(int k = 0; k < ArraySize(hs); k++) if(hs[k] != INVALID_HANDLE) IndicatorRelease(hs[k]);
   }
   Log("Stopped (reason " + IntegerToString(reason) + ")");
}

void OnTick() {}

void OnTimer()
{
   WriteFeatures();
}

// --- Output ---
void WriteFeatures()
{
   uint started = GetTickCount();
   if(!TerminalInfoInteger(TERMINAL_CONNECTED)) { Log("Not connected to the trade server; skipping this round"); return; }
   string rows[];
   for(int i = 0; i < ArraySize(symbols); i++)
   {
      string row;
      if(!BuildRow(i, row)) continue;
      int m = ArraySize(rows);
      ArrayResize(rows, m + 1);
      rows[m] = row;
   }
   int count = ArraySize(rows);
   if(count == 0) { Log("No rows this round (" + IntegerToString(GetTickCount() - started) + " ms); all symbols still loading"); return; }

   // Same text mode as G-Top777Amen_suffix's reader (FILE_TXT, Unicode).
   if(OutFolder() == "Unknown") { Log("Account company not known yet; not writing this round"); return; }
   FolderCreate(OutFolder(), FILE_COMMON);
   string tmp = OutPath("FXJEFE_Features.tmp");
   string out = OutPath("FXJEFE_Features.csv");
   int h = FileOpen(tmp, FILE_WRITE|FILE_TXT|FILE_COMMON);
   if(h == INVALID_HANDLE) { Log("Cannot write " + tmp + ": " + IntegerToString(GetLastError())); return; }
   FileWriteString(h, HEADER + "\r\n");
   for(int k = 0; k < count; k++) FileWriteString(h, rows[k] + "\r\n");
   FileClose(h);
   if(!FileMove(tmp, FILE_COMMON, out, FILE_COMMON|FILE_REWRITE))
   {
      Log("Could not replace " + out + " (" + IntegerToString(GetLastError()) + "); retrying next round");
      return;
   }

   if(KeepHistory)
   {
      string hist = OutPath("FXJEFE_Features_history.csv");
      int hh = FileOpen(hist, FILE_READ|FILE_WRITE|FILE_TXT|FILE_COMMON|FILE_SHARE_READ);
      if(hh != INVALID_HANDLE)
      {
         FileSeek(hh, 0, SEEK_END);
         if(FileTell(hh) == 0) FileWriteString(hh, HEADER + "\r\n");
         for(int k = 0; k < count; k++) FileWriteString(hh, rows[k] + "\r\n");
         FileClose(hh);
      }
      else Log("Cannot append " + hist + ": " + IntegerToString(GetLastError()));
   }
   Log("Wrote " + IntegerToString(count) + " of " + IntegerToString(ArraySize(symbols)) + " rows to Common\\Files\\" + out +
       " in " + IntegerToString(GetTickCount() - started) + " ms");
}

// Reads one indicator value. False until the terminal has the history and the indicator
// has calculated: such a symbol is skipped this round (no made-up fallback values) and
// tried again on the next timer.
bool Buf(int handle, int buffer, int shift, double &v)
{
   if(handle == INVALID_HANDLE) return false;
   double b[];
   if(CopyBuffer(handle, buffer, shift, 1, b) != 1) return false;
   if(b[0] == EMPTY_VALUE || !MathIsValidNumber(b[0])) return false;
   v = b[0];
   return true;
}

// Indicator handles that failed in OnInit (symbol not synced yet) are created again here.
void EnsureHandles(int i)
{
   string sym = symbols[i];
   if(atr_h[i]      == INVALID_HANDLE) atr_h[i]      = iATR(sym, Timeframe, ATR_Period);
   if(ema_fast_h[i] == INVALID_HANDLE) ema_fast_h[i] = iMA(sym, Timeframe, EMA_Fast_Period, 0, MODE_EMA, PRICE_CLOSE);
   if(ema_slow_h[i] == INVALID_HANDLE) ema_slow_h[i] = iMA(sym, Timeframe, EMA_Slow_Period, 0, MODE_EMA, PRICE_CLOSE);
   if(rsi_h[i]      == INVALID_HANDLE) rsi_h[i]      = iRSI(sym, Timeframe, RSI_Period, PRICE_CLOSE);
   if(bb_h[i]       == INVALID_HANDLE) bb_h[i]       = iBands(sym, Timeframe, BB_Period, 0, BB_Deviation, PRICE_CLOSE);
   if(stoch_h[i]    == INVALID_HANDLE) stoch_h[i]    = iStochastic(sym, Timeframe, Stochastic_K, Stochastic_D, Stochastic_Slow, MODE_SMA, STO_LOWHIGH);
   if(macd_h[i]     == INVALID_HANDLE) macd_h[i]     = iMACD(sym, Timeframe, MACD_Fast, MACD_Slow, MACD_Signal, PRICE_CLOSE);
   if(adx_h[i]      == INVALID_HANDLE) adx_h[i]      = iADX(sym, Timeframe, ADX_Period);
   if(cci_h[i]      == INVALID_HANDLE) cci_h[i]      = iCCI(sym, Timeframe, CCI_Period, PRICE_TYPICAL);
   if(willr_h[i]    == INVALID_HANDLE) willr_h[i]    = iWPR(sym, Timeframe, Williams_Period);
   if(obv_h[i]      == INVALID_HANDLE) obv_h[i]      = iOBV(sym, Timeframe, VOLUME_TICK);
   if(sar_h[i]      == INVALID_HANDLE) sar_h[i]      = iSAR(sym, Timeframe, SAR_Step, SAR_Maximum);
   if(rvi_h[i]      == INVALID_HANDLE) rvi_h[i]      = iRVI(sym, Timeframe, RVI_Period);
   if(ichi_h[i]     == INVALID_HANDLE) ichi_h[i]     = iIchimoku(sym, Timeframe, Ichimoku_Tenkan_Period, 26, 52);
}

bool Skip(int i, string why)
{
   if(!waiting[i]) Log("Waiting for " + symbols[i] + ": " + why + ". Skipped until it is ready (checked every round).");
   waiting[i] = true;
   return false;
}

bool BuildRow(int i, string &row)
{
   string sym = symbols[i];
   EnsureHandles(i);
   int shift = 0; // current bar, as in the original
   // Non-blocking checks first: in an EA, iTime/iClose/Copy* on a series that is not
   // synchronized can wait for the server. The indicator handles above already make the
   // terminal load the history in the background; until it is in, the symbol is skipped.
   if(!SeriesInfoInteger(sym, Timeframe, SERIES_SYNCHRONIZED)) return Skip(i, EnumToString(Timeframe) + " history still loading");
   int bars = (int)SeriesInfoInteger(sym, Timeframe, SERIES_BARS_COUNT);
   datetime t = iTime(sym, Timeframe, shift);
   double close = iClose(sym, Timeframe, shift);
   if(bars <= 0 || t == 0 || close == 0.0) return Skip(i, "no " + EnumToString(Timeframe) + " price history yet");

   double atr, ema_fast, ema_slow, rsi, macd_main, macd_signal, upper, lower, stochastic, cci, williams;
   double adx, rvi, obv, tenkan, sar;
   string missing = "";
   if(!Buf(atr_h[i], 0, shift, atr))                missing += " ATR";
   if(!Buf(ema_fast_h[i], 0, shift, ema_fast))      missing += " EMA_fast";
   if(!Buf(ema_slow_h[i], 0, shift, ema_slow))      missing += " EMA_slow";
   if(!Buf(rsi_h[i], 0, shift, rsi))                missing += " RSI";
   if(!Buf(macd_h[i], 0, shift, macd_main))         missing += " MACD";
   if(!Buf(macd_h[i], 1, shift, macd_signal))       missing += " MACD_signal";
   if(!Buf(bb_h[i], 1, shift, upper))               missing += " BB_upper";
   if(!Buf(bb_h[i], 2, shift, lower))               missing += " BB_lower";
   if(!Buf(stoch_h[i], 0, shift, stochastic))       missing += " Stochastic";
   if(!Buf(cci_h[i], 0, shift, cci))                missing += " CCI";
   if(!Buf(willr_h[i], 0, shift, williams))         missing += " Williams";
   if(!Buf(adx_h[i], 0, shift, adx))                missing += " ADX";
   if(!Buf(rvi_h[i], 0, shift, rvi))                missing += " RVI";
   if(!Buf(obv_h[i], 0, shift, obv))                missing += " OBV";
   if(!Buf(ichi_h[i], 0, shift, tenkan))            missing += " Ichimoku";
   if(!Buf(sar_h[i], 0, shift, sar))                missing += " SAR";
   if(missing != "") return Skip(i, "indicators not calculated yet:" + missing + " (" + IntegerToString(bars) + " bars)");
   if(waiting[i]) Log(sym + " is ready again");
   waiting[i] = false;

   double ema_diff  = ema_fast - ema_slow;
   double macd_diff = macd_main - macd_signal;
   double vwap      = CalcVWAP(sym, shift, close);
   double price_vwap_diff = close - vwap;
   double bb_position = (upper - lower) > 0 ? (close - lower) / (upper - lower) : 0.5;
   double roc        = CalcROC(sym, shift);
   double momentum   = CalcMomentum(sym, shift);
   double realized_vol = CalcRealizedVol(sym, shift);
   double chaikin_vol  = CalcChaikinVol(sym, shift);
   double volume_delta = CalcVolumeDelta(sym, shift);
   double ad_line    = CalcAD(sym, shift);
   double vol_osc    = CalcVolOsc(sym, shift);
   double supertrend = CalcSupertrend(i, shift, close);
   double hma        = CalcHMA(sym, shift, close);
   double dpo        = CalcDPO(sym, shift);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID), ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double point = SymbolInfoDouble(sym, SYMBOL_POINT);
   double spread = (ask != 0 && bid != 0 && point > 0) ? (ask - bid) / point : 2.0;
   double sentiment = rsi > 70 ? 0.8 : (rsi < 30 ? 0.2 : 0.5);

   row = TimeToString(t, TIME_DATE|TIME_MINUTES|TIME_SECONDS) + "," + sym + "," + Num(close, 8) + "," +
         Num(atr, 8) + "," + Num(ema_diff, 8) + "," + Num(rsi, 2) + "," + Num(macd_diff, 8) + "," +
         Num(vwap, 8) + "," + Num(price_vwap_diff, 8) + "," + Num(bb_position, 5) + "," + Num(roc, 5) + "," +
         Num(stochastic, 2) + "," + Num(cci, 2) + "," + Num(williams, 2) + "," + Num(momentum, 8) + "," +
         Num(realized_vol, 8) + "," + Num(chaikin_vol, 5) + "," + Num(adx, 2) + "," + Num(rvi, 5) + "," +
         Num(obv, 0) + "," + Num(volume_delta, 0) + "," + Num(ad_line, 2) + "," + Num(vol_osc, 5) + "," +
         Num(supertrend, 8) + "," + Num(hma, 8) + "," + Num(tenkan, 8) + "," + Num(sar, 8) + "," +
         Num(dpo, 8) + "," + Num(spread, 2) + "," + Num(sentiment, 2);
   return true;
}

// --- Price-based calculations (as in GenerateFeatures333, with full-count checks) ---
bool Closes(string sym, int shift, int count, double &out[])
{
   ArraySetAsSeries(out, true);
   return CopyClose(sym, Timeframe, shift, count, out) == count;
}
bool Highs(string sym, int shift, int count, double &out[])
{
   ArraySetAsSeries(out, true);
   return CopyHigh(sym, Timeframe, shift, count, out) == count;
}
bool Lows(string sym, int shift, int count, double &out[])
{
   ArraySetAsSeries(out, true);
   return CopyLow(sym, Timeframe, shift, count, out) == count;
}
bool TickVols(string sym, int shift, int count, long &out[])
{
   ArraySetAsSeries(out, true);
   return CopyTickVolume(sym, Timeframe, shift, count, out) == count;
}

double CalcVWAP(string sym, int shift, double fallback)
{
   double c[], h[], l[]; long v[];
   if(!Closes(sym, shift, VWAP_Period, c) || !Highs(sym, shift, VWAP_Period, h) ||
      !Lows(sym, shift, VWAP_Period, l) || !TickVols(sym, shift, VWAP_Period, v)) return fallback;
   double pv = 0.0, sv = 0.0;
   for(int i = 0; i < VWAP_Period; i++) { pv += (h[i] + l[i] + c[i]) / 3.0 * (double)v[i]; sv += (double)v[i]; }
   return sv > 0 ? pv / sv : c[0];
}

double CalcROC(string sym, int shift)
{
   double p[];
   if(!Closes(sym, shift, ROC_Period + 1, p) || p[ROC_Period] == 0) return 0.0;
   return (p[0] - p[ROC_Period]) / p[ROC_Period] * 100.0;
}

double CalcMomentum(string sym, int shift)
{
   double p[];
   if(!Closes(sym, shift, Momentum_Period + 1, p)) return 0.0;
   return p[0] - p[Momentum_Period];
}

double CalcRealizedVol(string sym, int shift)
{
   double p[];
   if(!Closes(sym, shift, RV_Period + 1, p)) return 0.0;
   double r[];
   ArrayResize(r, RV_Period);
   for(int i = 0; i < RV_Period; i++) r[i] = p[i + 1] != 0 ? MathLog(p[i] / p[i + 1]) : 0.0;
   return MathStandardDeviation(r) * MathSqrt(252 * 1440 / PeriodSeconds(Timeframe)); // as in the original
}

double CalcChaikinVol(string sym, int shift)
{
   double h[], l[];
   if(!Highs(sym, shift, Chaikin_Period, h) || !Lows(sym, shift, Chaikin_Period, l)) return 0.0;
   double ef = 0.0, es = 0.0, af = 2.0 / (10 + 1), aslow = 2.0 / (Chaikin_Period + 1);
   for(int i = Chaikin_Period - 1; i >= 0; i--)
   {
      double range = h[i] - l[i];
      ef = af * range + (1 - af) * ef;
      es = aslow * range + (1 - aslow) * es;
   }
   return es != 0 ? (ef - es) / es * 100.0 : 0.0;
}

double CalcVolumeDelta(string sym, int shift)
{
   long v[]; double c[];
   if(!TickVols(sym, shift, Volume_Delta_Period, v) || !Closes(sym, shift, Volume_Delta_Period, c)) return 0.0;
   double d = 0.0;
   for(int i = 0; i < Volume_Delta_Period - 1; i++)
   {
      if(c[i] > c[i + 1]) d += (double)v[i];
      else if(c[i] < c[i + 1]) d -= (double)v[i];
   }
   return d;
}

double CalcAD(string sym, int shift)
{
   double c[], h[], l[]; long v[];
   if(!Closes(sym, shift, AD_Period, c) || !Highs(sym, shift, AD_Period, h) ||
      !Lows(sym, shift, AD_Period, l) || !TickVols(sym, shift, AD_Period, v)) return 0.0;
   double ad = 0.0;
   for(int i = 0; i < AD_Period; i++)
   {
      double mfm = h[i] != l[i] ? ((c[i] - l[i]) - (h[i] - c[i])) / (h[i] - l[i]) : 0.0;
      ad += mfm * (double)v[i];
   }
   return ad;
}

double CalcVolOsc(string sym, int shift)
{
   long v[];
   if(!TickVols(sym, shift, Vol_Osc_Slow_Period, v)) return 0.0;
   double ef = 0.0, es = 0.0, af = 2.0 / (Vol_Osc_Fast_Period + 1), aslow = 2.0 / (Vol_Osc_Slow_Period + 1);
   for(int i = Vol_Osc_Slow_Period - 1; i >= 0; i--)
   {
      ef = af * (double)v[i] + (1 - af) * ef;
      es = aslow * (double)v[i] + (1 - aslow) * es;
   }
   return es != 0 ? (ef - es) / es * 100.0 : 0.0;
}

double CalcSupertrend(int idx, int shift, double fallback)
{
   string sym = symbols[idx];
   double h[], l[], c[], a[];
   ArraySetAsSeries(a, true);
   if(!Highs(sym, shift, Supertrend_Period + 1, h) || !Lows(sym, shift, Supertrend_Period + 1, l) ||
      !Closes(sym, shift, Supertrend_Period + 1, c) ||
      CopyBuffer(atr_h[idx], 0, shift, Supertrend_Period + 1, a) != Supertrend_Period + 1) return fallback;
   double upper_band = (h[0] + l[0]) / 2 + Supertrend_Multiplier * a[0];
   double lower_band = (h[0] + l[0]) / 2 - Supertrend_Multiplier * a[0];
   if(shift == 0)
   {
      if(c[1] > st_last[idx]) st_up[idx] = true;
      else if(c[1] < st_last[idx]) st_up[idx] = false;
      st_last[idx] = st_up[idx] ? lower_band : upper_band;
   }
   return st_up[idx] ? lower_band : upper_band;
}

double CalcHMA(string sym, int shift, double fallback)
{
   double p[];
   if(!Closes(sym, shift, HMA_Period * 2, p)) return fallback;
   double diff[];
   ArrayResize(diff, HMA_Period);
   int half = HMA_Period / 2;
   for(int i = 0; i < HMA_Period; i++)
   {
      double s1 = 0.0, w1 = 0.0, s2 = 0.0, w2 = 0.0;
      for(int j = 0; j < half; j++)       { s1 += p[i + j] * (half - j);       w1 += (half - j); }
      for(int j = 0; j < HMA_Period; j++) { s2 += p[i + j] * (HMA_Period - j); w2 += (HMA_Period - j); }
      double wma1 = w1 > 0 ? s1 / w1 : 0.0;
      double wma2 = w2 > 0 ? s2 / w2 : 0.0;
      diff[i] = 2 * wma1 - wma2;
   }
   int sq = (int)MathSqrt(HMA_Period);
   double s = 0.0, w = 0.0;
   for(int i = 0; i < sq; i++) { s += diff[i] * (sq - i); w += (sq - i); }
   return w > 0 ? s / w : p[0];
}

// Detrended Price Oscillator: price minus the simple average of DPO_Period closes
// displaced back by DPO_Period/2 + 1 bars.
double CalcDPO(string sym, int shift)
{
   int back = DPO_Period / 2 + 1;
   double p[];
   if(!Closes(sym, shift, DPO_Period + back, p)) return 0.0;
   double sum = 0.0;
   for(int i = back; i < back + DPO_Period; i++) sum += p[i];
   return p[0] - sum / DPO_Period;
}
