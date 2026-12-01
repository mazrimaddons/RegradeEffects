-- Optional first-party diagnostics adapter. No windows, events, input or disk IO.
-- This file is bundled locally with each participating addon; the recorder is optional.
local Diagnostics={contract=1,version="1.0.0"}
local STRINGS={"action","control","reason","state","result","phase","api","kind","version","channel","actor","target"}
local NUMBERS={"queueMs","delayMs","readyInMs","dueMs","lateMs","count","pending","index","amount","duration","size","offset","sampleDropped","channel"}
local BOOLEANS={"enabled","ok","success","ready","active","visible","focused","selected"}
local function token(v,n)return type(v)=="string"and #v>0 and #v<=n and v:match("^[A-Za-z0-9_.:/%-]+$")~=nil end
local function identifier(v)return token(v,48)and v:match("^[A-Za-z][A-Za-z0-9_.%-]*$")~=nil end
local function finite(v)return type(v)=="number"and v==v and v>-9e15 and v<9e15 end
local function alias(v)return token(v,5)and v:match("^[pu][1-9][0-9]*$")~=nil end
local function field(object,key)local ok,v=pcall(function()return object and object[key]end);if ok then return v end end
local function protected(fn,...)
 local ok,value=pcall(fn,...)
 return ok and value==true
end
local function copy(fields)
 local out,count={},0
 if type(fields)~="table"then return out end
 for _,key in ipairs(STRINGS)do
  local value=field(fields,key)
  if count<16 and token(value,64)and((key~="actor"and key~="target")or alias(value))then
   out[key]=value;count=count+1
  end
 end
 for _,key in ipairs(NUMBERS)do local value=field(fields,key)
  if count<16 and finite(value)then out[key]=value;count=count+1 end
 end
 for _,key in ipairs(BOOLEANS)do local value=field(fields,key)
  if count<16 and type(value)=="boolean"then out[key]=value;count=count+1 end
 end
 return out
end
function Diagnostics.new(api,source,version)
 local self={}
 local valid=identifier(source)
 version=token(version,64)and version or "local"
 local lastBridge,connected=nil,false
 local changes,changeCount,rates,rateCount={},0,{},0
 local function bridge()
  local b=field(api,"_MazrimDiagnostics")
  if type(b)~="table"or field(b,"contract")~=1 or type(field(b,"ready"))~="function"
   or type(field(b,"emit"))~="function"or not protected(b.ready)then return nil end
  if b~=lastBridge then
   lastBridge=b;connected=false;changes={};changeCount=0;rates={};rateCount=0
  end
  return b
 end
 local function send(b,event,fields)
  if not valid or not identifier(event)then return false end
  if not connected then
   connected=protected(b.emit,source,"addon.connected",{version=version,ready=true})
  end
  return protected(b.emit,source,event,copy(fields))
 end
 local function clock()
  local object=field(api,"Time");local fn=field(object,"GetUiMsec")
  if type(fn)~="function"then return nil end
  local ok,v=pcall(fn,object);if ok and finite(v)and v>=0 then return v end
 end
 function self:emit(event,fields)
  return protected(function()local b=bridge();return b and send(b,event,fields)or false end)
 end
 function self:changed(key,signature,event,fields)
  return protected(function()
   if not identifier(key)then return false end
   local kind=type(signature)
   if kind~="string"and kind~="number"and kind~="boolean"then return false end
   if kind=="string"and #signature>256 or kind=="number"and not finite(signature)then return false end
   local b=bridge();if not b then return false end
   local old=changes[key]
   if old and old.value==signature then return false end
   if not old and changeCount>=64 then return false end
   if not send(b,event,fields)then return false end
   if not old then changeCount=changeCount+1 end
   changes[key]={value=signature};return true
  end)
 end
 function self:rate(event,fields,intervalMs)
  return protected(function()
   if not identifier(event)then return false end
   local b=bridge();if not b then return false end
   local now=clock();local old=rates[event]
   local interval=finite(intervalMs)and math.max(100,math.min(60000,intervalMs))or 1000
   if old and(not now or not old.time or now>=old.time and now-old.time<interval)then return false end
   if not old and rateCount>=64 then return false end
   if not old then rateCount=rateCount+1 end
   rates[event]={time=now}
   return send(b,event,fields)
  end)
 end
 function self:actor(domain,raw)
  local ok,value=pcall(function()
   local b=bridge();if not b or type(field(b,"actor"))~="function"then return nil end
   return b.actor(domain,raw)
  end)
  return ok and alias(value)and value or nil
 end
 function self:reset()
  lastBridge=nil;connected=false;changes={};changeCount=0;rates={};rateCount=0
  return true
 end
 return self
end
return Diagnostics
