INSERT INTO categories (source_id, source_key, display_name, normalized_name)
SELECT source.id, item.source_key, item.display_name, item.normalized_name
FROM data_sources source
CROSS JOIN (
    VALUES
        ('AB001', '心肺肌力訓練課程', '心肺肌力訓練課程'),
        ('AB002', '舞動舞蹈課程', '舞動舞蹈課程'),
        ('AB003', '靜態伸展課程', '靜態伸展課程'),
        ('AB005', '基礎樂活課程', '基礎樂活課程'),
        ('AB006', 'Les Mills 國際系統課程', 'les mills 國際系統課程'),
        ('AB007', 'MOSSA國際系統課程', 'mossa國際系統課程'),
        ('CA001', '飛輪心率課程', '飛輪心率課程'),
        ('SX001', 'STUDIO X', 'studio x')
) AS item(source_key, display_name, normalized_name)
WHERE source.code = 'WORLD_GYM_TW'
ON CONFLICT (source_id, source_key) DO UPDATE SET
    display_name = EXCLUDED.display_name,
    normalized_name = EXCLUDED.normalized_name,
    updated_at = now();
