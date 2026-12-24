extends RefCounted
## Lớp vẽ (VisualInstance3D.layers) và lớp va chạm dùng chung.

## Cảnh chung: camera chính và gương đều thấy.
const WORLD := 1
## Xe người chơi bản đầy đủ và vật đổ bóng của nó: chỉ camera chính thấy.
const PLAYER_FULL := 2
## Xe người chơi bản rút gọn: chỉ gương thấy.
const PLAYER_LOD := 4
## Chi tiết nhỏ của cảnh mà gương bỏ qua.
const DETAIL := 8

## Bản nhẹ của vật mà camera chính đã có bản đẹp: chỉ gương thấy.
const MIRROR_ONLY := 16

const MAIN_CAMERA := WORLD | PLAYER_FULL | DETAIL
const MIRROR_CAMERA := WORLD | PLAYER_LOD | MIRROR_ONLY

## Lớp va chạm duy nhất của v0.1: đường, lan can, xe khác.
const SOLID := 1
