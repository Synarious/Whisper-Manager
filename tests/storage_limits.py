"""Account history budgets, background cleanup, and timestamp regressions."""
from pathlib import Path

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute(r'''
localClock=1800000000
serverClock=localClock
function time() return localClock end
function GetServerTime() return serverClock end
function UnitName() return 'Me','Realm' end
function GetRealmName() return 'Realm' end
timers={}
C_Timer={After=function(_,fn) timers[#timers+1]=fn end}
function DrainTimers()
    local ticks=0
    while #timers>0 do
        ticks=ticks+1
        assert(ticks<100, 'cleanup failed to finish')
        table.remove(timers,1)()
    end
    return ticks
end
WhisperManager={
    MAX_HISTORY_LINES=2500, RECENT_CHAT_EXPIRY=72*3600, windows={},
    CLASS_TOKEN_TO_ID={MAGE=8},
    RETENTION_OPTIONS={{value='mode1',keepCount=10,keepMonths=3,deleteMonths=3}},
    GetFullPlayerName=function() return 'Me-Realm' end,
    IsSafeToOperate=function() return true end,
    UpdateFloatingButtonUnreadStatus=function() end,
    CloseWindow=function() end,
    Print=function() end,
}
WhisperManager_Config={settings={historyRetentionMode='none'}}
''')
lua.execute((ROOT / 'Modules/Data.lua').read_text(encoding='utf-8'))
lua.execute(r'''
local a=WhisperManager
local cap=a.MAX_HISTORY_LINES
local db={__schema=1, c_Legacy={__display='Legacy'}}
WhisperManager_HistoryDB=db
-- A write into oversized legacy history keeps its newest records and the exact new entry.
for i=cap+5,1,-1 do db.c_Legacy[#db.c_Legacy+1]={timestamp=serverClock-cap-6+i} end
local entry,rebuild=a:AddMessageToHistory('c_Legacy','Legacy','Me','new','MAGE')
assert(rebuild and #db.c_Legacy==cap and db.c_Legacy[cap]==entry)
assert(db.c_Legacy[1].timestamp==serverClock-cap+1 and db.c_Legacy.__display=='Legacy')
assert(entry.t==serverClock and entry.a=='Me-Realm' and entry.c==8)
local nextEntry,rebuild=a:AddMessageToHistory('c_Legacy','Legacy','Me','next')
assert(not rebuild and #db.c_Legacy==cap and db.c_Legacy[cap]==nextEntry)
db.c_Overflow={}
for i=1,cap+5 do db.c_Overflow[i]={t=serverClock+i} end
a:RunHistoryRetentionCleanup()
assert(#db.c_Overflow==cap and db.c_Overflow[1].t==serverClock+6)

-- Retention uses server time even when the local clock jumps. When the server
-- time API exists but cannot supply a timestamp yet, wait before pruning by age.
WhisperManager_Config.settings.historyRetentionMode='mode1'
localClock=serverClock+91*86400
local recent={t=serverClock}
local expired={t=serverClock-91*86400}
WhisperManager_HistoryDB={__schema=1,c_Recent={recent},c_Expired={expired}}
local savedServerClock=serverClock
serverClock=0
a:RunHistoryRetentionCleanup()
assert(WhisperManager_HistoryDB.c_Expired[1]==expired)
serverClock=savedServerClock
a:RunHistoryRetentionCleanup()
assert(WhisperManager_HistoryDB.c_Recent[1]==recent and WhisperManager_HistoryDB.c_Expired==nil)

-- Existing account history is processed over multiple callbacks. An append
-- during cleanup survives. The whole least recent conversation is removed.
WhisperManager_Config.settings.historyRetentionMode='none'
db={__schema=1}
WhisperManager_HistoryDB=db
for person=1,21 do
    local history={}
    db[('c_%02d'):format(person)]=history
    for i=1,cap do history[i]={t=person*cap+i} end
end
-- The first conversation began earliest, but recently received a message.
db.c_01[cap].t=serverClock-1
a:RunHistoryRetentionCleanup(true)
assert(db.c_01[1].t==cap+1 and #timers==1)
table.remove(timers,1)()
assert(#timers==1 and #db.c_01==cap)
local live=a:AddMessageToHistory('c_Live','Live','Live','while cleaning')
assert(DrainTimers()>1)
assert(#db.c_01==cap and db.c_02==nil and db.c_03==nil and #db.c_04==cap)
assert(db.c_Live[1]==live)
local function totalMessages()
    local count=0
    for key,history in pairs(db) do if key~='__schema' then count=count+#history end end
    return count
end
assert(totalMessages()==47501)

-- At exactly 50,000 no conversation is removed. The next message evicts
-- one whole conversation, even when that puts the count below 50,000.
db.c_Standby={}
for i=1,cap-1 do db.c_Standby[i]={t=20+i} end
-- Reindex the externally seeded fixture before testing live writes.
a:RunHistoryRetentionCleanup()
assert(totalMessages()==50000 and #db.c_Standby==cap-1)
serverClock=1 -- A low timestamp must not evict the conversation just written.
local early=a:AddMessageToHistory('c_Early','Early','Early','new conversation')
assert(db.c_Early[1]==early and db.c_Standby==nil and totalMessages()==47502)
serverClock=savedServerClock

-- A pending cleanup cannot modify a different database after reset.
a:RunHistoryRetentionCleanup(true)
WhisperManager_HistoryDB={__schema=1,c_Reset={{t=serverClock}}}
DrainTimers()
assert(#WhisperManager_HistoryDB.c_Reset==1 and #db.c_04==cap)

-- Activity expires independently of the saved auto-hide preference.
WhisperManager_RecentChats={}
a:SetChatAutoHidden('c_Quiet',true)
a:UpdateRecentChat('c_Stale','Stale',false,'Stale')
localClock=localClock+73*3600
serverClock=serverClock+73*3600
a:UpdateRecentChat('c_New','New',false,'New')
assert(a:IsChatAutoHidden('c_Quiet') and WhisperManager_RecentChats.c_Stale==nil)
''')
print('Passed: history caps, live writes during cleanup, server time, and mute expiry.')
