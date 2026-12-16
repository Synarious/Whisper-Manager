"""History retention, identity aliases, pagination, sound and row reuse."""
from pathlib import Path
import runpy
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[1]
lua = runpy.run_path(str(ROOT / 'tests/theme_smoke.py'))['lua']
lua.execute(r'''
function time() return 1800000000 end
function date(fmt,t) return os.date(fmt,t) end
function UnitName() return 'Me','Realm' end
function GetRealmName() return 'Realm' end
function Ambiguate(s) return s end
ChatTypeInfo={EMOTE={r=1,g=1,b=1},SAY={r=1,g=1,b=1}}
RAID_CLASS_COLORS={}
local a=WhisperManager
a.windows={}
a.CLASS_ID_TO_TOKEN={}; a.CLASS_TOKEN_TO_ID={}
a.TrimWhitespace=function(self,s) return s:match('^%s*(.-)%s*$') end
''')
for name in ('Modules/SchemaValidator.lua', 'Modules/Data.lua', 'Modules/RecentChats.lua', 'UI/HistoryViewer.lua'):
    lua.execute((ROOT / name).read_text(encoding='utf-8'))
lua.execute(r'''
local a=WhisperManager
local month=30*24*60*60
a.schemaValidationPassed=true
assert(a:ResolveBNetID('|Ks7 |k','bnet_Friend#123')=='Friend')
assert(a:ResolveBNetID('|Kp123|k','bnet_Friend#123')=='Friend')
assert(a:ResolveBNetID('|Ks7 |k')=='BNet Friend')
a.settings.historyRetentionMode='mode1'
local recent={timestamp=time(),author='Friend-Realm',message='legacy recent'}
local current={t=time(),a='Friend-Realm',m='current'}
WhisperManager_HistoryDB={__schema=1,
 c_Legacy={__display='preserve metadata',recent,{timestamp=time()-12*month,author='Friend',message='expired'}},
 c_Current={current}, c_Order={},
 c_Unknown={{m='unknown timestamp'},{t=time()-12*month,m='preserve entire conversation'}},
 c_Nan={{t=0/0,m='unknown timestamp'}}}
for i=1,10 do WhisperManager_HistoryDB.c_Order[i]={t=time(),m=tostring(i)} end
a:RunHistoryRetentionCleanup()
assert(#WhisperManager_HistoryDB.c_Legacy==1 and WhisperManager_HistoryDB.c_Legacy[1]==recent)
assert(WhisperManager_HistoryDB.c_Legacy.__display=='preserve metadata')
assert(WhisperManager_HistoryDB.c_Current[1]==current)
assert(#WhisperManager_HistoryDB.c_Unknown==2 and #WhisperManager_HistoryDB.c_Nan==1)
for i,e in ipairs(WhisperManager_HistoryDB.c_Order) do assert(e.m==tostring(i)) end
a:RunHistoryRetentionCleanup()
for i,e in ipairs(WhisperManager_HistoryDB.c_Order) do assert(e.m==tostring(i)) end
-- Keep-count protection and the general age cutoff remain independent.
a.settings.historyRetentionMode='mode2'
WhisperManager_HistoryDB.c_Protected={}
for i=1,21 do WhisperManager_HistoryDB.c_Protected[i]={t=time()-5*month,m=tostring(i)} end
a:RunHistoryRetentionCleanup()
assert(#WhisperManager_HistoryDB.c_Protected==20 and WhisperManager_HistoryDB.c_Protected[1].m=='2')
a.settings.historyRetentionMode='none'
local count=#WhisperManager_HistoryDB.c_Protected
a:RunHistoryRetentionCleanup(); assert(#WhisperManager_HistoryDB.c_Protected==count)
a:RunDebugRetentionCleanup()
assert(#WhisperManager_HistoryDB.c_Protected==3 and #WhisperManager_HistoryDB.c_Unknown==2)
a.schemaValidationPassed=false
local snapshot=WhisperManager_HistoryDB.c_Protected
a.settings.historyRetentionMode='mode1'
a:RunHistoryRetentionCleanup(); a:RunDebugRetentionCleanup()
assert(WhisperManager_HistoryDB.c_Protected==snapshot)
a.schemaValidationPassed=true

-- User input and server events reuse the original saved key, without renaming it.
WhisperManager_HistoryDB={__schema=1,['c_Friend-Realm']={current}}
local key,target=a:ResolvePlayerIdentifiers('friend')
assert(key=='c_Friend-Realm' and target=='Friend-Realm')
assert(a:ResolvePlayerIdentifiers('FRIEND-Realm')==key)
assert(a:ResolvePlayerIdentifiers('c_friend-Realm')==key)
local new=a:ResolvePlayerIdentifiers('Newfriend')
assert(a:ResolvePlayerIdentifiers('NEWFRIEND-Realm')==new)
assert(a:ResolvePlayerIdentifiers('Friend-OtherRealm')~=key)

-- The same display renderer honors successive backlog requests.
WhisperManager_HistoryDB[key]={}
for i=1,200 do WhisperManager_HistoryDB[key][i]={t=time(),a='Friend-Realm',m='message'..i} end
local history={lines={}}
function history:Clear() self.lines={} end
function history:AddMessage(s) self.lines[#self.lines+1]=s end
function history:ScrollToBottom() end
function history:SetMaxLines(n) self.capacity=n end
local window={isBNet=false,History=history}
a:DisplayHistory(window,key)
assert(#history.lines==101 and history.lines[2]:find('message101',1,true))
window.__wm_historyRenderLimit=150
a:DisplayHistory(window,key)
assert(#history.lines==151 and history.lines[2]:find('message51',1,true))
window.__wm_historyRenderLimit=200
a:DisplayHistory(window,key)
assert(#history.lines==201 and history.lines[2]:find('message1',1,true))
for i,entry in ipairs(WhisperManager_HistoryDB[key]) do entry.t=time()-(201-i)*86400 end
a:DisplayHistory(window,key)
assert(#history.lines==401 and history.capacity>=#history.lines)
assert(history.lines[2]:find('message1',1,true))

-- Disabled sound has a persistent value distinct from an unset default.
SOUNDKIT.TELL_MESSAGE=3081
local soundCalls=0
PlaySound=function() soundCalls=soundCalls+1 end
a:SetSetting('notificationSound',0)
a:PlayNotificationSound(); a.settings=a:LoadSettings(); a:PlayNotificationSound()
assert(soundCalls==0 and a:GetSetting('notificationSound')==0)
a:SetSetting('notificationSound','None (Disabled)')
a:PlayNotificationSound(); a:PlayNotificationSound()
assert(soundCalls==0 and a:GetSetting('notificationSound')==0)
a:SetSetting('notificationSound',3081); a:PlayNotificationSound(); assert(soundCalls==1)

-- Count all frame/region allocations, including repeated searching and opening.
allocations=0
local create=CreateFrame
local combat=true
function InCombatLockdown() return combat end
function CreateFrame(kind,name,parent,template)
 allocations=allocations+1
 local frame=create(kind,name,parent,template)
 if name then _G[name]=frame end
 frame.SetPropagateKeyboardInput=function()
  assert(not InCombatLockdown(), 'SetPropagateKeyboardInput is blocked in combat')
 end
 frame.template=template
 frame.GetFontString=function() return nil end
 frame.Clear=function(self) self.lines={} end
 frame.AddMessage=function(self,s) self.lines=self.lines or {}; self.lines[#self.lines+1]=s end
 frame.GetNumMessages=function(self) return self.lines and #self.lines or 0 end
 if kind=='ScrollFrame' and template=='UIPanelScrollFrameTemplate' then
  function frame:GetHeight() return self.height or parent.height - 90 end
  function frame:SetScrollChild(child)
   self.scrollChild=child
   function child:SetHeight(height) self.height=height end
  end
  function frame:GetVerticalScroll() return self.offset or 0 end
  function frame:GetVerticalScrollRange()
   return math.max(0, self.scrollChild.height - self:GetHeight())
  end
  function frame:SetVerticalScroll(offset)
   self.offset=math.max(0, math.min(offset, self:GetVerticalScrollRange()))
   if self.scripts.OnVerticalScroll then self.scripts.OnVerticalScroll(self, self.offset) end
  end
  frame.ScrollBar={
   GetValue=function() return frame:GetVerticalScroll() end,
   GetMinMaxValues=function() return 0, frame:GetVerticalScrollRange() end,
   SetValue=function(_, value) frame:SetVerticalScroll(value) end,
  }
 end
 local texture,font=frame.CreateTexture,frame.CreateFontString
 frame.CreateTexture=function(self,...)
  allocations=allocations+1
  local region=texture(self,...)
  region.SetShown=function(self,shown) if shown then self:Show() else self:Hide() end end
  return region
 end
 frame.CreateFontString=function(self,...) allocations=allocations+1; return font(self,...) end
 return frame
end
-- First open in combat must preserve the SavedVariables table and Escape handling.
local recentChats={}
WhisperManager_RecentChats=recentChats
a:ToggleRecentChatsFrame()
local recentFrame=a.recentChatsFrame
assert(recentFrame:IsShown() and WhisperManager_RecentChats==recentChats)
recentFrame.scripts.OnKeyDown(recentFrame,'ESCAPE')
assert(not recentFrame:IsShown())
combat=false
local allocated=allocations
local row=a.recentChatsFrame.rows[1]
for i=1,20 do a:RefreshRecentChats() end
assert(allocations==allocated and a.recentChatsFrame.rows[1]==row)
a.recentChatsFrame.searchBox:SetText('no matching conversation'); a:RefreshRecentChats()
assert(not row:IsShown())
a.recentChatsFrame.searchBox:SetText(''); a:RefreshRecentChats()
assert(row:IsShown() and allocations==allocated)
-- Pool click handlers must follow the new data after reordering/filtering.
local opened
a.OpenConversation=function(self,key) opened=key; return true end
WhisperManager_HistoryDB={__schema=1,['c_New-Realm']={{t=time(),a='New-Realm',m='new'}}}
WhisperManager_RecentChats={}
a:RefreshRecentChats()
row.scripts.OnClick(row,'LeftButton')
assert(opened=='c_New-Realm' and allocations==allocated)

a:ToggleHistoryFrame()
assert(a.historyFrame and a.historyFrame:IsShown())
local browserAllocated=allocations
local browserRow=a.historyFrame.rows[1]
for i=1,20 do a:RefreshHistoryList('') end
assert(allocations==browserAllocated and a.historyFrame.rows[1]==browserRow)
a:RefreshHistoryList('no match'); assert(not browserRow:IsShown())
a:RefreshHistoryList('New'); assert(browserRow:IsShown() and allocations==browserAllocated)
local selected
local showDetail=a.ShowHistoryDetail
a.ShowHistoryDetail=function(self,key) selected=key end
browserRow.scripts.OnClick(browserRow); assert(selected=='c_New-Realm')
a.ShowHistoryDetail=showDetail
a:ShowHistoryDetail(selected,'New')
assert(#a.historyFrame.detailScrollFrame.lines==1 and a.historyFrame.detailScrollFrame.lines[1]:find('new',1,true))
a:ToggleHistoryFrame(); assert(not a.historyFrame:IsShown())
a:ToggleHistoryFrame(); assert(a.historyFrame:IsShown() and allocations==browserAllocated)
WhisperManager_HistoryDB[selected]=nil
a:RefreshVisibleHistoryBrowser()
assert(not browserRow:IsShown() and #a.historyFrame.detailScrollFrame.lines==0)
assert(not a.historyFrame.exportBtn:IsShown() and a.historyFrame.exportBtn.playerKey==nil)
assert(a.historyFrame.detailTitle:GetText()=='Select a conversation')

-- Both lists keep only viewport-sized row pools, even at the end of a large result.
local function keyFor(i) return string.format('c_Contact%03d-Realm', i) end
local getDisplayName=a.GetDisplayNameFromKey
a.GetDisplayNameFromKey=function(self,key)
 if key==keyFor(250) then return 'Contact250|r' end
 return getDisplayName(self,key)
end
WhisperManager_HistoryDB={__schema=1}
for i=1,250 do
 WhisperManager_HistoryDB[keyFor(i)]={{t=time()-i,a=keyFor(i),m='test'}}
end
a:RefreshRecentChats()
a:RefreshHistoryList('')
local historyFrame=a.historyFrame
local historyList=historyFrame.listScrollFrame
local recentList=recentFrame.scrollFrame
assert(#historyFrame.rows<=14 and #recentFrame.rows<=8)

recentList.scripts.OnMouseWheel(recentList,-1)
assert(recentList:GetVerticalScroll()==40)
historyFrame.scripts.OnKeyDown(historyFrame,'PAGEDOWN')
assert(historyList:GetVerticalScroll()==200 and browserRow.conversation.playerKey==keyFor(5))
recentList.ScrollBar:SetValue(90)
assert(recentFrame.rows[1]==row and row.conversation.playerKey==keyFor(3))
row.scripts.OnClick(row,'RightButton')
assert(a:IsChatAutoHidden(keyFor(3)) and not a:IsChatAutoHidden(keyFor(1)))
row.scripts.OnClick(row,'LeftButton')
assert(opened==keyFor(3))

a.ShowHistoryDetail=function(self,key) selected=key end
historyList.ScrollBar:SetValue(41*40)
browserRow.scripts.OnClick(browserRow)
assert(selected==keyFor(41) and historyFrame.rows[1]==browserRow)
historyList.height=710
historyList.scripts.OnSizeChanged(historyList)
assert(historyFrame.rows[18]:IsShown())
historyList.height=510
historyList.scripts.OnSizeChanged(historyList)
assert(not historyFrame.rows[18]:IsShown())

historyList.ScrollBar:SetValue(historyList:GetVerticalScrollRange())
local last
for _, slot in ipairs(historyFrame.rows) do
 if slot:IsShown() then last=slot end
end
last.scripts.OnClick(last)
assert(selected==keyFor(250) and #historyFrame.rows<=19)
a:RefreshHistoryList('Contact250')
assert(historyList:GetVerticalScroll()==0 and browserRow.conversation.playerKey==keyFor(250))
assert(browserRow.nameText:GetText()=='Contact250||r')
a.ShowHistoryDetail=showDetail

recentList.ScrollBar:SetValue(recentList:GetVerticalScrollRange())
recentFrame.searchBox:SetText('Contact250')
a:RefreshRecentChats()
assert(recentList:GetVerticalScroll()==0 and row.conversation.playerKey==keyFor(250))
assert(row.nameText:GetText()=='Contact250||r')
assert(not recentFrame.rows[2]:IsShown() and #recentFrame.rows<=8)
a.GetDisplayNameFromKey=getDisplayName
''')
templates = ElementTree.parse(ROOT / 'Whisper-Manager.xml').findall('{*}Frame')
propagating_templates = {
    frame.get('name') for frame in templates
    if frame.get('virtual') == 'true' and frame.get('propagateKeyboardInput') == 'true'
}
assert propagating_templates.intersection(lua.eval('WhisperManager.recentChatsFrame.template').split(','))

# Use the client's UTF-8 comparator contract for names outside ASCII.
lua.globals().strcmputf8i = lambda a, b: 0 if a.casefold() == b.casefold() else 1
lua.execute(r'''
WhisperManager_HistoryDB={['c_Élodie-Realm']={}}
assert(WhisperManager:ResolvePlayerIdentifiers('élodie')=='c_Élodie-Realm')
''')
print('Passed: legacy/invalid history retention, stable ordering, metadata, identity aliases, pagination, persistent mute, pooled rows and history access.')
