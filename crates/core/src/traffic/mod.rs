//! Xe do máy lái chạy trên mạng đường: bám xe, đổi làn, nhường ở nút giao, dừng đèn đỏ. Đây là nơi duy nhất quyết định chuyển động
//! của chúng; game chỉ vẽ lại.
//!
//! Dùng: `Traffic::new`, `set_target`, `populate`, rồi cứ mỗi `TICK` giây mô phỏng gọi `step` một lần. Cùng seed và cùng đầu vào thì ra
//! cùng kết quả tới từng bit.
//!
//! Ba điều giữ cho xe không đâm nhau và không kẹt:
//! - Trên một làn, xe sau luôn giữ được khoảng để dừng dù xe trước phanh chết (`follow::safe`).
//! - Vào nút giao phải được cấp quyền (`junction.rs`). Quyền có thứ tự: quyền cấp sau chờ quyền cấp trước đi khỏi chỗ hai đường chạm
//!   nhau, nên không có vòng chờ nhau trong nút. Chỉ cấp khi bên kia nút còn chỗ.
//! - Đổi làn (`lanes.rs`) chỉ bắt đầu khi xe sau ở làn kia còn kịp phanh êm; suốt lúc đổi, xe chiếm cả hai làn.
//!
//! Xe máy (`bike.rs`) đi chung làn với ô tô, vị trí ngang là số liên tục; cách giữ cho chúng không chạm ai ghi ở đầu file đó.
//!
//! Người đi bộ ở `walkers/`: đi trên vỉa hè, qua đường, và xe nhường họ thế nào ghi ở đầu `walkers/mod.rs`.
//!
//! Tình huống bất ngờ và xe đỗ ở `scenario/`; vai diễn là xe và người trong chính các danh sách ở đây.
//!
//! Thêm vật cản khác: mọi thứ trên đường là một `Slot` có bề ngang riêng (`lo`, `hi`, `wide`), và
//! xe chỉ bám thứ nằm chắn ngang phần đường của nó. Vật không phải xe thì thêm một giá trị vào `Who` và đặt `Slot` như `player.rs` đang
//! làm cho người chơi, `walkers/cross.rs` làm cho người qua đường: ô tô (`ahead_where`) và xe máy (`view`) đều đọc từ đó.

mod bike;
pub mod body;
mod density;
mod detail;
mod flow;
pub mod follow;
mod junction;
mod lanes;
pub mod map;
mod player;
pub mod scenario;
mod sight;
mod sim;
pub mod snapshot;
mod spawn;
mod spec;
pub mod walkers;

pub use bike::Ride;
pub use body::Body;
pub use density::{Density, Level, Region, lane_km};
pub use detail::{Detail, Zones};
pub use flow::Passage;
pub use player::Player;
pub use scenario::Book;
pub use sight::{Hidden, Sight};
pub use sim::{Car, Event, TICK, Traffic, Why};
pub use snapshot::TrafficSnapshot;
pub use spec::{BikeKind, DriverKind, Spec, VehicleKind};
pub use walkers::{Doing, Walker, WalkerKind};
