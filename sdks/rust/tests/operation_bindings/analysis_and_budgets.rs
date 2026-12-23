{
    operation!("GET /agent_api/v1/schedules", "GET", "/agent_api/v1/schedules", member.schedules().list(&Default::default()));
    operation!("GET /agent_api/v1/work_analysis", "GET", "/agent_api/v1/work_analysis", member.work().analysis(&Default::default()));
    operation!("GET /agent_api/v1/workspaces/{workspace_public_id}/conversations/{conversation_public_id}/turns/{turn_public_id}/variants/{public_id}", "GET", "/agent_api/v1/workspaces/fixture/conversations/fixture/turns/fixture/variants/fixture", member.workspace("fixture").unwrap().conversation("fixture").unwrap().turns().turn("fixture").unwrap().variant("fixture").unwrap().fetch());
    operation!("GET /api/v1/admin/model_usage/analysis", "GET", "/api/v1/admin/model_usage/analysis", platform.model_usage_analysis(&Default::default()));
}
