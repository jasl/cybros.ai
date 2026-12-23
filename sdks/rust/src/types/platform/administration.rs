use super::*;
use crate::credentials::SecretString;
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Agent {
    pub public_id: String,
    pub handle: Option<String>,
    pub display_name: Option<String>,
    pub status: crate::types::names::AgentStatus,
    pub agent_identifier: Option<String>,
    pub named_agent_scope: Option<String>,
    pub description: Option<String>,
    pub derived_from_public_id: Option<String>,
    #[serde(flatten)]
    pub extra: JsonObject,
}
#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum ApiKeyPlane {
    Member,
    ExecutorTransport,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ApiKey {
    pub public_id: String,
    pub name: String,
    pub note: Option<String>,
    pub plane: ApiKeyPlane,
    pub created_at: String,
    pub last_used_at: Option<String>,
    pub revoked_at: Option<String>,
    pub usable: bool,
    #[serde(flatten)]
    pub extra: JsonObject,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ApiKeyGrant {
    pub api_key: ApiKey,
    pub secret: SecretString,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct UsageCounters {
    pub request_count: u64,
    pub input_tokens: u64,
    pub cache_read_tokens: u64,
    pub cache_creation_tokens: u64,
    pub output_tokens: u64,
    pub reasoning_tokens: u64,
    pub total_tokens: u64,
    pub cost_amount: String,
    pub cost_complete: bool,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct UsagePoint {
    pub bucket_start_at: String,
    #[serde(flatten)]
    pub counters: UsageCounters,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct UsageReport {
    pub unit: crate::types::names::UsageUnit,
    pub series: Vec<UsagePoint>,
    pub totals: UsageCounters,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct UserUsageBreakdown {
    pub current_month: UsageCounters,
    pub last_7_days: UsageCounters,
    pub total: UsageCounters,
    pub quota_spent_amount: String,
    #[serde(flatten)]
    pub extra: JsonObject,
}
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct UserQuota {
    pub public_id: String,
    pub kind: String,
    pub handle: Option<String>,
    pub display_name: Option<String>,
    pub email: Option<String>,
    pub role: String,
    pub status: String,
    pub cost_limit: Option<String>,
    pub cost_limit_period: String,
    pub cost_limit_reached: bool,
    pub usage: UserUsageBreakdown,
    pub created_at: String,
    #[serde(flatten)]
    pub extra: JsonObject,
}
