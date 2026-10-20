/// Quotes [value] as an SQL string literal for just_database.
String sqlText(String? value) => value == null ? 'NULL' : "'${value.replaceAll("'", "''")}'";
