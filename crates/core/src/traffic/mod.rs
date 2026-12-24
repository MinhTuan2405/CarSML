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
//! Thêm loại xe hẹp đi chung làn hay vật cản khác (V04-02, V04-05): mọi thứ trên đường là một `Slot` có bề ngang riêng (`lo`, `hi`), và
//! xe chỉ bám thứ nằm chắn ngang phần đường của nó.

pub mod body;
pub mod follow;
mod junction;
mod lanes;
pub mod map;
mod player;
mod sim;
mod spawn;
mod spec;

pub use body::Body;
pub use player::Player;
pub use sim::{Car, Event, TICK, Traffic, Why};
pub use spec::{DriverKind, Spec, VehicleKind};
