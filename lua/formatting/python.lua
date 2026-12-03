return function(buf_name)
	return {
		{ "black", buf_name },
		{ "isort", "--profile", "black", "--case-sensitive", buf_name },
	}
end
