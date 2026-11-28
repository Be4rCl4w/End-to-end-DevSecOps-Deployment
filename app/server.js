const express = require('express');
const path = require('path');
const app = express();
const PORT = process.env.PORT || 3000;

// Middleware
app.use(express.json());
app.use(express.static('public'));

// Backup quotes (fallback if API fails)
const backupQuotes = [
  { content: "The only way to do great work is to love what you do.", author: "Steve Jobs", category: "motivation" },
  { content: "Infrastructure as Code is not just about automation, it's about consistency.", author: "DevOps Wisdom", category: "devops" },
  { content: "Automate everything you can, so you can focus on what matters.", author: "DevOps Principle", category: "devops" },
  { content: "The cloud is not a place, it's a way of doing IT.", author: "Cloud Native", category: "cloud" },
  { content: "Continuous improvement is better than delayed perfection.", author: "Mark Twain", category: "motivation" },
  { content: "Monitoring is not about collecting data, it's about gaining insights.", author: "SRE Handbook", category: "devops" },
  { content: "Fail fast, learn faster.", author: "Agile Manifesto", category: "tech" },
  { content: "The best way to predict the future is to create it.", author: "Peter Drucker", category: "motivation" }
];

// API Routes
app.get('/api/quotes/random', async (req, res) => {
  try {
    const response = await fetch('https://api.quotable.io/random');
    const quote = await response.json();
    res.json({
      content: quote.content,
      author: quote.author,
      category: 'general'
    });
  } catch (error) {
    const random = backupQuotes[Math.floor(Math.random() * backupQuotes.length)];
    res.json(random);
  }
});

app.get('/api/quotes/category/:category', (req, res) => {
  const { category } = req.params;
  const filtered = backupQuotes.filter(q => q.category === category);
  if (filtered.length > 0) {
    const random = filtered[Math.floor(Math.random() * filtered.length)];
    res.json(random);
  } else {
    res.json(backupQuotes[Math.floor(Math.random() * backupQuotes.length)]);
  }
});

app.get('/api/health', (req, res) => {
  res.json({ status: 'healthy', service: 'ABCloudOps Quote Generator' });
});

// Serve index.html for root
app.get('/', (req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'index.html'));
});

app.listen(PORT, () => {
  console.log(`🚀 ABCloudOps Quote Generator running on port ${PORT}`);
});