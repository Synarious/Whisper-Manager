"""Incoming whispers append to an existing transcript and preserve its scroll."""
from pathlib import Path
import runpy

ROOT = Path(__file__).resolve().parents[1]
lua = runpy.run_path(str(ROOT / 'tests/theme_smoke.py'))['lua']
for name in ('Modules/SchemaValidator.lua', 'Modules/Data.lua'):
    lua.execute((ROOT / name).read_text(encoding='utf-8'))

lua.execute(r'''
local a = WhisperManager
local now = 1800000000
function time() return now end
function GetServerTime() return now end
function date(format, timestamp) return os.date('!'..format, timestamp) end
function UnitName() return 'Me','Realm' end
function GetRealmName() return 'Realm' end
ChatTypeInfo={EMOTE={r=1,g=1,b=1},SAY={r=1,g=1,b=1}}
RAID_CLASS_COLORS={}
a.CLASS_ID_TO_TOKEN={}
a.RECENT_CHAT_EXPIRY=72*3600
a.schemaValidationPassed=true
a.settings.enableTaskbarAlert=false
a.IsSilentModeEnabled=function() return true end
a.TrimWhitespace=function(self,text) return text:match('^%s*(.-)%s*$') end
a.PlayNotificationSound=function() end
a.UpdateFloatingButtonUnreadStatus=function() end

local eventFrame
local create=CreateFrame
function CreateFrame(...)
    eventFrame=create(...)
    return eventFrame
end
a:RegisterChatEvents()
CreateFrame=create

local key='c_Friend-Realm'
local history={}
for i=1,100 do history[i]={a='Friend-Realm',m='saved '..i,t=now} end
WhisperManager_HistoryDB={[key]=history}
WhisperManager_RecentChats={}
local transcript={messages={}, offset=0, clears=0}
function transcript:Clear() self.messages={}; self.clears=self.clears+1 end
function transcript:SetMaxLines() end
function transcript:AddMessage(text) self.messages[#self.messages+1]=text end
function transcript:GetScrollOffset() return self.offset end
function transcript:GetMaxScrollRange() return #self.messages-5 end
function transcript:SetScrollOffset(offset) self.offset=offset end
function transcript:ScrollToBottom() self.offset=0 end
local win={History=transcript,IsShown=function() return true end}
a.windows={[key]=win}
a:DisplayHistory(win,key)
transcript.offset=25

local function whisper(text,lineID)
    eventFrame.scripts.OnEvent(eventFrame,'CHAT_MSG_WHISPER',text,'Friend-Realm',
        nil,nil,nil,nil,nil,nil,nil,nil,lineID)
end
local item='|cffaabbcc|Hitem:42:0:0|h[Cool Sword]|h|r'
local received=item..' |Tunknown|t https://example.test/path(a) *emote*'
whisper(received,101)
assert(#history==100 and history[100].m==received)
assert(transcript.clears==1 and #transcript.messages==102 and transcript.offset==26)
local line=transcript.messages[102]
assert(line:find(item,1,true))
assert(line:find('||Tunknown||t',1,true))
assert(line:find('|Hwm_url:https://example.test/path(a)|h',1,true))
assert(line:find('|cffffffff*emote*|r',1,true))

now=now+86400
whisper('next day',102)
assert(transcript.clears==1 and #transcript.messages==104 and transcript.offset==28)
assert(transcript.messages[103]:find('-----',1,true))
transcript.offset=0
whisper('at bottom',103)
assert(transcript.clears==1 and #transcript.messages==105 and transcript.offset==0)

local invalid=a:FormatWhisperBody('|Hwm_url:spoof|h[Fake]|h |Hitem:bad|h[Bad]|h || literal')
assert(invalid=='||Hwm_url:spoof||h[Fake]||h ||Hitem:bad||h[Bad]||h || literal')
assert(a:FormatWhisperBody('|Kp42|k')=='|Kp42|k')
local playerLink='|Hplayer:Friend-Realm:101:WHISPER:Friend-Realm|h[Friend]|h'
assert(a:FormatWhisperBody(playerLink)==playerLink)

local uncensored=0
C_ChatInfo={
    UncensorChatLine=function(id) assert(id==106); uncensored=uncensored+1 end,
    GetChatLineText=function(id) assert(id==106); return 'revealed' end,
}
whisper('|Hcensoredmessage:106|h[Filtered]|h',105)
local consumed,revealed=a:HandleCensoredWhisperLink(key,'censoredmessage:106')
assert(consumed and not revealed and uncensored==0)
whisper('|Hchatfilter:censoredmessage:106|h[Filtered]|h',106)
consumed,revealed=a:HandleCensoredWhisperLink(key,'chatfilter:censoredmessage:106')
assert(consumed and revealed and uncensored==1 and history[100].m=='revealed')
''')

print('Passed: live appends, pagination offset, day divider, literal markup, links and censored line identity.')
