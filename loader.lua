local url

if game.PlaceId == 7006496598 then
    url = "https://raw.githubusercontent.com/curvedflame/Lavaware/refs/heads/main/rtyjh.lua"

elseif game.PlaceId == 3623096087 then
    url = "https://raw.githubusercontent.com/curvedflame/Lavaware/refs/heads/main/musclelegends.lua"

elseif game.PlaceId == 8737899170 then
    url = "https://raw.githubusercontent.com/curvedflame/Lavaware/refs/heads/main/petsim.lua"

elseif game.PlaceId == 142823291 then
    url = "https://raw.githubusercontent.com/curvedflame/Lavaware/refs/heads/main/mm2.lua"

else
    url = "https://raw.githubusercontent.com/curvedflame/Lavaware/refs/heads/main/universal.lua"
end

loadstring(game:HttpGet(url))()
 
