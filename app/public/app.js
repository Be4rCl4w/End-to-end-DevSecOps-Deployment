// ABCloudOps Quote Generator - Main JavaScript

let currentQuote = null;
let quotesRead = parseInt(localStorage.getItem('quotesRead')) || 0;
let todayQuotes = parseInt(localStorage.getItem('todayQuotes')) || 0;
let currentCategory = 'all';

// Initialize on page load
document.addEventListener('DOMContentLoaded', () => {
    updateStats();
    checkDailyReset();
});

// Get new quote
async function getNewQuote() {
    const quoteCard = document.getElementById('quoteCard');
    const quoteText = document.getElementById('quoteText');
    const quoteAuthor = document.getElementById('quoteAuthor');
    const quoteCategory = document.getElementById('quoteCategory');
    const loadingOverlay = document.getElementById('loadingOverlay');
    
    // Show loading
    loadingOverlay.classList.add('active');
    quoteCard.classList.add('loading');
    
    try {
        const endpoint = currentCategory === 'all' 
            ? '/api/quotes/random' 
            : `/api/quotes/category/${currentCategory}`;
            
        const response = await fetch(endpoint);
        const quote = await response.json();
        
        // Simulate minimum loading time for better UX
        await new Promise(resolve => setTimeout(resolve, 500));
        
        // Update quote
        currentQuote = quote;
        quoteText.textContent = quote.content;
        quoteAuthor.textContent = `— ${quote.author}`;
        quoteCategory.textContent = quote.category ? `#${quote.category}` : '';
        
        // Update stats
        quotesRead++;
        todayQuotes++;
        localStorage.setItem('quotesRead', quotesRead);
        localStorage.setItem('todayQuotes', todayQuotes);
        updateStats();
        
        // Add animation
        quoteCard.style.animation = 'none';
        setTimeout(() => {
            quoteCard.style.animation = 'fadeIn 0.6s ease';
        }, 10);
        
    } catch (error) {
        console.error('Error fetching quote:', error);
        quoteText.textContent = 'Failed to load quote. Please try again.';
        quoteAuthor.textContent = '— ABCloudOps';
    } finally {
        loadingOverlay.classList.remove('active');
        quoteCard.classList.remove('loading');
    }
}

// Copy quote to clipboard
async function copyQuote() {
    if (!currentQuote) {
        showNotification('⚠️ No quote to copy!');
        return;
    }
    
    const text = `"${currentQuote.content}" — ${currentQuote.author}`;
    
    try {
        await navigator.clipboard.writeText(text);
        showNotification('✅ Quote copied to clipboard!');
    } catch (error) {
        // Fallback for older browsers
        const textarea = document.createElement('textarea');
        textarea.value = text;
        document.body.appendChild(textarea);
        textarea.select();
        document.execCommand('copy');
        document.body.removeChild(textarea);
        showNotification('✅ Quote copied to clipboard!');
    }
}

// Share quote
function shareQuote() {
    if (!currentQuote) {
        showNotification('⚠️ No quote to share!');
        return;
    }
    
    const text = `"${currentQuote.content}" — ${currentQuote.author}\n\n💡 Get inspired at ABCloudOps Quote Generator`;
    const url = window.location.href;
    
    if (navigator.share) {
        navigator.share({
            title: 'ABCloudOps Quote',
            text: text,
            url: url
        }).catch(() => {
            fallbackShare(text);
        });
    } else {
        fallbackShare(text);
    }
}

// Fallback share (copy link)
function fallbackShare(text) {
    const shareUrl = `https://twitter.com/intent/tweet?text=${encodeURIComponent(text)}`;
    window.open(shareUrl, '_blank');
}

// Filter by category
function filterCategory(category) {
    currentCategory = category;
    
    // Update active button
    document.querySelectorAll('.category-btn').forEach(btn => {
        btn.classList.remove('active');
    });
    event.target.classList.add('active');
    
    // Get new quote
    getNewQuote();
}

// Update stats display
function updateStats() {
    document.getElementById('quotesRead').textContent = quotesRead;
    document.getElementById('todayQuotes').textContent = todayQuotes;
}

// Check if it's a new day and reset daily stats
function checkDailyReset() {
    const lastDate = localStorage.getItem('lastDate');
    const today = new Date().toDateString();
    
    if (lastDate !== today) {
        todayQuotes = 0;
        localStorage.setItem('todayQuotes', 0);
        localStorage.setItem('lastDate', today);
        updateStats();
    }
}

// Show notification
function showNotification(message) {
    const notification = document.createElement('div');
    notification.style.cssText = `
        position: fixed;
        top: 20px;
        right: 20px;
        background: white;
        padding: 15px 25px;
        border-radius: 10px;
        box-shadow: 0 4px 15px rgba(0, 0, 0, 0.2);
        z-index: 2000;
        animation: slideIn 0.3s ease;
        font-weight: 600;
    `;
    notification.textContent = message;
    document.body.appendChild(notification);
    
    setTimeout(() => {
        notification.style.animation = 'slideOut 0.3s ease';
        setTimeout(() => notification.remove(), 300);
    }, 2000);
}

// Add CSS animations for notifications
const style = document.createElement('style');
style.textContent = `
    @keyframes slideIn {
        from { transform: translateX(400px); opacity: 0; }
        to { transform: translateX(0); opacity: 1; }
    }
    @keyframes slideOut {
        from { transform: translateX(0); opacity: 1; }
        to { transform: translateX(400px); opacity: 0; }
    }
`;
document.head.appendChild(style);

// Keyboard shortcuts
document.addEventListener('keydown', (e) => {
    if (e.key === 'n' || e.key === 'N') {
        getNewQuote();
    } else if (e.key === 'c' || e.key === 'C') {
        copyQuote();
    } else if (e.key === 's' || e.key === 'S') {
        shareQuote();
    }
});