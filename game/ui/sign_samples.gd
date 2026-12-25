extends RefCounted
## Chữ và số ví dụ cho các biển có nội dung thay đổi, để vẽ hình trong thư viện biển và bảng chụp thử (dev/signs_shots.gd).

const ALL := {
	"P.127": [{"value": 40}, {"value": 60}, {"value": 80}, {"value": 100}], "DP.134": [{"value": 50}],
	"P.121": [{"value": 70}, {"value": 8}, {"value": 35}, {"value": 100}], "R.306": [{"value": 60}],
	"I.414c": [{"groups": [{"arrow": "up", "lines": ["BẮC NINH 25 km", "LẠNG SƠN 95 km"]}, {"arrow": "right", "lines": ["HẢI PHÒNG 96 km"]}]}],
	"I.414d": [{"groups": [{"arrow": "up", "lines": ["LẠNG SƠN 96 km"]}, {"arrow": "left", "lines": ["BẮC NINH 20 km"]}, {"arrow": "right", "lines": ["HẢI DƯƠNG 51 km", "HẢI PHÒNG 96 km"]}]}],
	"I.449": [{"text": ["AH14"]}], "TEN_PHO": [{"text": ["PHỐ NAM"]}],
	"IE.452": [{"number": "CT.00", "text": ["CAO TỐC THỬ", "EXPRESSWAY"], "value": 100}],
	"IE.454": [{"text": ["PHỐ NAM", "PHỐ TÂY", "PHỐ ĐÔNG"], "km": 1}], "IE.464a": [{"text": ["PHỐ NAM"]}], "IE.467b": [{"text": ["400"]}], "IE.464b": [{"text": ["PHỐ NAM", "PHỐ ĐÔNG"]}],
	"S.501": [{"extra_text": "800 m"}], "S.502": [{"extra_text": "200 m"}], "S.509b": [{"extra_text": "LỐI RA"}],
}


## Biển mẫu đầu tiên của một mã, dạng mà `Face.draw` nhận.
static func of(code: String) -> Dictionary:
	var item: Dictionary = ALL.get(code, [{}])[0].duplicate()
	item.code = code
	if item.has("text"):
		item.text = PackedStringArray(item.text)
	if code == "IE.452":
		item.min_kmh = 60.0
	return item
