-- TABLE: row_markers --
CREATE TABLE row_markers (
    id UUID PRIMARY KEY,
    part_id UUID NOT NULL REFERENCES project_parts(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    row INTEGER NOT NULL CHECK (row >= 1),
    name VARCHAR(50) NOT NULL,
    description VARCHAR(140),
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    deleted_at TIMESTAMPTZ
);

-- INDEXES --
CREATE INDEX idx_row_markers_sync ON row_markers (user_id, updated_at);
CREATE INDEX idx_row_markers_part ON row_markers (part_id);

-- TRIGGERS --
CREATE TRIGGER trg_row_markers_updated_at
    BEFORE UPDATE ON row_markers
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- ROW LEVEL SECURITY --
ALTER TABLE row_markers ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can manage their own row markers"
    ON row_markers
    FOR ALL
    TO authenticated
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

-- UPDATE ATOMIC SYNC RPC --
CREATE OR REPLACE FUNCTION sync_user_projects(
    p_user_id uuid,
    p_payload jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY definer -- Executes with creator privileges, ensuring safe execution under RLS rules
AS $$
BEGIN
    -- 1. BULK UPSERT FOR PROJECTS
    INSERT INTO projects (id, user_id, name, slug, status, notes, craft_type, pattern_name, created_at, updated_at, deleted_at)
    SELECT
        (proj->>'id')::uuid,
        p_user_id,
        proj->>'name',
        proj->>'slug',
        proj->>'status',
        proj->>'notes',
        proj->>'craftType',
        proj->>'patternName',
        (proj->>'createdAt')::timestamptz,
        (proj->>'updatedAt')::timestamptz,
        (proj->>'deletedAt')::timestamptz
    FROM jsonb_array_elements(p_payload->'projects') AS proj
    ON conflict (id) DO UPDATE SET
        name = EXCLUDED.name,
        slug = EXCLUDED.slug,
        status = EXCLUDED.status,
        notes = EXCLUDED.notes,
        craft_type = EXCLUDED.craft_type,
        pattern_name = EXCLUDED.pattern_name,
        updated_at = EXCLUDED.updated_at,
        deleted_at = EXCLUDED.deleted_at;
    
    -- 2. BULK UPSERT FOR PROJECT PARTS
    INSERT INTO project_parts (id, project_id, user_id, name, slug, needle_size, yarn_details, notes, current_rows, total_rows, created_at, updated_at, deleted_at)
    SELECT
        (part->>'id')::uuid,
        (part->>'projectId')::uuid,
        p_user_id,
        part->>'name',
        part->>'slug',
        part->>'needleSize',
        part->>'yarnDetails',
        part->>'notes',
        (part->>'currentRows')::integer,
        (part->>'totalRows')::integer,
        (part->>'createdAt')::timestamptz,
        (part->>'updatedAt')::timestamptz,
        (part->>'deletedAt')::timestamptz
    FROM jsonb_array_elements(p_payload->'parts') AS part
    ON conflict(id) DO UPDATE SET
        name = EXCLUDED.name,
        slug = EXCLUDED.slug,
        current_rows = EXCLUDED.current_rows,
        total_rows = EXCLUDED.total_rows,
        needle_size = EXCLUDED.needle_size,
        yarn_details = EXCLUDED.yarn_details,
        notes = EXCLUDED.notes,
        updated_at = EXCLUDED.updated_at,
        deleted_at = EXCLUDED.deleted_at;
    
    -- 3. BULK UPSERT FOR SECONDARY COUNTERS
    INSERT INTO secondary_counters (id, part_id, user_id, name, notes, starts_on_global_row, rows_per_repeat, total_repeats, created_at, updated_at, deleted_at)
    SELECT
        (counter->>'id')::uuid,
        (counter->>'partId')::uuid,
        p_user_id,
        counter->>'name',
        counter->>'notes',
        (counter->>'startsOnGlobalRow')::integer,
        (counter->>'rowsPerRepeat')::integer,
        (counter->>'totalRepeats')::integer,
        (counter->>'createdAt')::timestamptz,
        (counter->>'updatedAt')::timestamptz,
        (counter->>'deletedAt')::timestamptz
    FROM jsonb_array_elements(p_payload->'secondary_counters') AS counter
    ON conflict(id) DO UPDATE SET
        name = EXCLUDED.name,
        starts_on_global_row = EXCLUDED.starts_on_global_row,
        rows_per_repeat = EXCLUDED.rows_per_repeat,
        total_repeats = EXCLUDED.total_repeats,
        notes = EXCLUDED.notes,
        updated_at = EXCLUDED.updated_at,
        deleted_at = EXCLUDED.deleted_at;
    
    -- 4. BULK UPSET FOR ROW MARKERS (Backward-compatible with COALESCE if older clients omit the key)
    INSERT INTO row_markers (id, part_id, user_id, row, name, description, created_at, updated_at, deleted_at)
    SELECT
        (marker->>'id')::uuid,
        (marker->>'partId')::uuid,
        p_user_id,
        (marker->>'row')::integer,
        marker->>'name',
        marker->>'description',
        (marker->>'createdAt')::timestamptz,
        (marker->>'updatedAt')::timestamptz,
        (marker->>'deletedAt')::timestamptz
    FROM jsonb_array_elements(COALESCE(p_payload->'row_markers','[]'::jsonb)) AS marker
    ON conflict(id) DO UPDATE SET
        row = EXCLUDED.row,
        name = EXCLUDED.name,
        description = EXCLUDED.description,
        updated_at = EXCLUDED.updated_at,
        deleted_at = EXCLUDED.deleted_at;
END;
$$;